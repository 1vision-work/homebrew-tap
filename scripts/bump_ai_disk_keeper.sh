#!/usr/bin/env bash
# Functions run in if-conditions and $(...) on purpose; each one checks its own errors.
# shellcheck disable=SC2310,SC2311
# Brings Casks/ai-disk-keeper.rb up to date with the GitHub releases of datntpro/ai-disk-keeper.
#
# Takes the newest published, non-draft, non-pre-release release whose tag is v<X.Y.Z> (macOS; the
# Windows releases use win-v* tags and are never looked at) and that has AI-Disk-Keeper-<X.Y.Z>.dmg
# fully uploaded. The cask only moves forward (Homebrew's version order). Before the .dmg is pinned:
#   - it must match the SHA-256 digest GitHub shows for the file (when it shows one);
#   - it must carry a valid notarization ticket, and so must the app inside;
#   - the app must have bundle id io.github.datntpro.aidiskkeeper and the release's version, signed
#     with Developer ID by team QY666Y743S (codesign --verify --deep --strict, spctl).
# Anything else fails closed: the cask is left as it is and the script exits non-zero.
# Prints "ai-disk-keeper <version>" on stdout when it changed the cask.
# Needs (macOS): gh (GH_TOKEN), jq, curl, shasum, brew, hdiutil, codesign, spctl, xcrun stapler.
set -euo pipefail

TEAM_ID="QY666Y743S"
BUNDLE_ID="io.github.datntpro.aidiskkeeper"
APP_NAME="AI Disk Keeper.app"
token="ai-disk-keeper"
repo="${ADK_REPO:-datntpro/ai-disk-keeper}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail()
{
  echo "${token}: $*: not updating" >&2
  exit 1
}

releases="$(gh api "repos/${repo}/releases?per_page=50")"

tag="$(jq -r '
  [ .[]
    | select(.draft | not)
    | select(.prerelease | not)
    | select(.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))
    | . as $r
    | select(any(.assets[];
        .name == ("AI-Disk-Keeper-" + ($r.tag_name | ltrimstr("v")) + ".dmg")
        and .state == "uploaded")) ]
  | sort_by(.published_at) | last | .tag_name // empty' <<<"${releases}")"
if [[ -z "${tag}" ]]
then
  echo "${token}: no release with a macOS .dmg yet" >&2
  exit 0
fi
version="${tag#v}"
file="${root}/Casks/${token}.rb"
current=""
[[ ! -f "${file}" ]] || current="$(sed -n 's/^  version "\(.*\)"$/\1/p' "${file}")"
if [[ -n "${current}" ]] &&
  ! HOMEBREW_DEVELOPER=1 brew ruby -e 'exit(Version.new(ARGV[0]) > Version.new(ARGV[1]) ? 0 : 1)' "${version}" "${current}"
then
  echo "${token}: ${current} is current (newest release: ${version})" >&2
  exit 0
fi

name="AI-Disk-Keeper-${version}.dmg"
url="https://github.com/${repo}/releases/download/${tag}/${name}"
work="$(mktemp -d)"
curl -fsSL --retry 3 -o "${work}/${name}" "${url}"
sha="$(shasum -a 256 "${work}/${name}" | cut -d' ' -f1)"
digest="$(jq -r --arg tag "${tag}" --arg name "${name}" \
  '.[] | select(.tag_name == $tag) | .assets[] | select(.name == $name) | .digest // empty' <<<"${releases}")"
if [[ -n "${digest}" && "${digest}" != "sha256:${sha}" ]]
then
  fail "downloaded ${name} has sha256 ${sha}, GitHub lists ${digest}"
fi

dmg="${work}/${name}"
xcrun stapler validate -q "${dmg}" || fail "the .dmg has no valid notarization ticket"
spctl -a -t open --context context:primary-signature "${dmg}" 2>/dev/null || fail "Gatekeeper rejects the .dmg"
info="$(codesign -dv "${dmg}" 2>&1)" || fail "the .dmg is not signed"
grep -qx "TeamIdentifier=${TEAM_ID}" <<<"${info}" || fail "the .dmg is not signed by team ${TEAM_ID}"

mnt="$(mktemp -d)"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "${mnt}" "${dmg}" >/dev/null || fail "cannot mount the .dmg"
trap 'hdiutil detach -force "${mnt}" >/dev/null 2>&1 || true' EXIT
app="${mnt}/${APP_NAME}"
[[ -d "${app}" ]] || fail "no ${APP_NAME} in the .dmg"
codesign --verify --deep --strict "${app}" 2>/dev/null || fail "codesign --verify --deep --strict failed"
info="$(codesign -dvv "${app}" 2>&1)" || fail "the app is not signed"
grep -qx "TeamIdentifier=${TEAM_ID}" <<<"${info}" || fail "the app is not signed by team ${TEAM_ID}"
grep -qx "Authority=Developer ID Application: .* (${TEAM_ID})" <<<"${info}" ||
  fail "the app is not signed with a Developer ID Application certificate"
spctl -a -t exec "${app}" 2>/dev/null || fail "Gatekeeper rejects the app"
xcrun stapler validate -q "${app}" || fail "the app has no valid notarization ticket"
bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Contents/Info.plist")"
[[ "${bid}" == "${BUNDLE_ID}" ]] || fail "bundle id is ${bid}, expected ${BUNDLE_ID}"
short="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${app}/Contents/Info.plist")"
[[ "${short}" == "${version}" ]] || fail "the app is version ${short}, the release is ${version}"
hdiutil detach "${mnt}" >/dev/null
trap - EXIT
echo "${token}: verified ${name}: Developer ID ${TEAM_ID}, notarized, version ${short}" >&2
rm -rf "${work}"

bash "${root}/scripts/render_ai_disk_keeper.sh" "${token}" "${version}" "${sha}" >&2
echo "${token} ${version}"
