#!/usr/bin/env bash
# Functions run in if-conditions and $(...) on purpose; each one checks its own errors.
# shellcheck disable=SC2310,SC2311
# Brings the VisKey casks up to date with the GitHub releases of 1vision-work/VisKey.
#
#   scripts/bump.sh                 both casks
#   scripts/bump.sh viskey@beta     one cask
#
#   viskey@beta  newest v* release that has its macOS .dmg, pre-release or not
#   viskey       newest stable (non pre-release) v* release that has its macOS .dmg;
#                Casks/viskey.rb is created the first time a stable release exists
#
# A cask only moves forward (Homebrew's version order). Before a .dmg is pinned it must:
#   - match the SHA-256 digest GitHub shows for the file (when it shows one);
#   - be notarized with a valid stapled ticket, and so must the VisKey.app inside;
#   - hold VisKey.app with bundle id org.viskey.inputmethod and the release's version, signed
#     with Developer ID by team QY666Y743S (codesign --verify --deep --strict, spctl).
# Anything else fails closed: the cask is left as it is and the script exits non-zero.
# Each cask runs in its own process, so a bad .dmg for one does not stop the other.
# Prints the casks it changed on stdout ("viskey@beta 1.1.0-beta.8"), one per line.
# Needs (macOS): gh (GH_TOKEN), jq, curl, shasum, brew, hdiutil, codesign, spctl, xcrun stapler.
set -euo pipefail

TEAM_ID="QY666Y743S"
BUNDLE_ID="org.viskey.inputmethod"
repo="${VISKEY_REPO:-1vision-work/VisKey}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${1:-}" != "--one" ]]
then
  tokens=("$@")
  [[ ${#tokens[@]} -gt 0 ]] || tokens=("viskey@beta" "viskey")
  failed=0
  for token in "${tokens[@]}"
  do
    if ! bash "${BASH_SOURCE[0]}" --one "${token}"
    then
      echo "${token}: not updated (see above)" >&2
      failed=1
    fi
  done
  exit "${failed}"
fi

token="${2:?token}"
case "${token}" in
  viskey@beta) stable_only=0 ;;
  viskey) stable_only=1 ;;
  *)
    echo "unknown cask ${token}" >&2
    exit 2
    ;;
esac

releases="$(gh api "repos/${repo}/releases?per_page=50")"

# newest_tag <stable_only:0|1>: newest published v* release whose macOS .dmg is fully uploaded.
# Tags without the "v" are skipped: the cask URL is .../download/v#{version}/...
newest_tag()
{
  jq -r --arg stable "$1" '
    [ .[]
      | select(.draft | not)
      | select(.tag_name | startswith("v"))
      | select($stable == "0" or (.prerelease | not))
      | . as $r
      | select(any(.assets[];
          .name == ("VisKey-" + ($r.tag_name | ltrimstr("v")) + "-macOS.dmg")
          and .state == "uploaded")) ]
    | sort_by(.published_at) | last | .tag_name // empty' <<<"${releases}"
}

current_version()
{
  local file="${root}/Casks/$1.rb"
  [[ -f "${file}" ]] || return 0
  sed -n 's/^  version "\(.*\)"$/\1/p' "${file}"
}

newer()
{ # newer <a> <b>: is a > b in Homebrew's version order?
  HOMEBREW_DEVELOPER=1 brew ruby -e 'exit(Version.new(ARGV[0]) > Version.new(ARGV[1]) ? 0 : 1)' "$1" "$2"
}

fail()
{
  echo "${token}: $*: not updating" >&2
  exit 1
}

# verify_dmg <dmg> <version>: signature, notarization and identity checks, fail closed.
verify_dmg()
{
  local dmg="$1" version="$2" app info short bid
  xcrun stapler validate -q "${dmg}" || fail "the .dmg has no valid notarization ticket"
  spctl -a -t open --context context:primary-signature "${dmg}" 2>/dev/null ||
    fail "Gatekeeper rejects the .dmg"
  info="$(codesign -dv "${dmg}" 2>&1)" || fail "the .dmg is not signed"
  grep -qx "TeamIdentifier=${TEAM_ID}" <<<"${info}" || fail "the .dmg is not signed by team ${TEAM_ID}"

  mnt="$(mktemp -d)"
  hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "${mnt}" "${dmg}" >/dev/null ||
    fail "cannot mount the .dmg"
  # Detach before any exit from here on.
  trap 'hdiutil detach -force "${mnt}" >/dev/null 2>&1 || true' EXIT
  app="${mnt}/VisKey.app"
  [[ -d "${app}" ]] || fail "no VisKey.app in the .dmg"
  codesign --verify --deep --strict "${app}" 2>/dev/null || fail "codesign --verify --deep --strict failed"
  info="$(codesign -dvv "${app}" 2>&1)" || fail "VisKey.app is not signed"
  grep -qx "TeamIdentifier=${TEAM_ID}" <<<"${info}" || fail "VisKey.app is not signed by team ${TEAM_ID}"
  grep -qx "Authority=Developer ID Application: .* (${TEAM_ID})" <<<"${info}" ||
    fail "VisKey.app is not signed with a Developer ID Application certificate"
  spctl -a -t exec "${app}" 2>/dev/null || fail "Gatekeeper rejects VisKey.app"
  xcrun stapler validate -q "${app}" || fail "VisKey.app has no valid notarization ticket"
  bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Contents/Info.plist")"
  [[ "${bid}" == "${BUNDLE_ID}" ]] || fail "bundle id is ${bid}, expected ${BUNDLE_ID}"
  short="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${app}/Contents/Info.plist")"
  [[ "${short}" == "${version}" ]] || fail "VisKey.app is version ${short}, the release is ${version}"
  hdiutil detach "${mnt}" >/dev/null
  trap - EXIT
  echo "${token}: verified $(basename "${dmg}"): Developer ID ${TEAM_ID}, notarized, version ${short}" >&2
}

tag="$(newest_tag "${stable_only}")"
if [[ -z "${tag}" ]]
then
  echo "${token}: no release with a macOS .dmg yet" >&2
  exit 0
fi
version="${tag#v}"
current="$(current_version "${token}")"
if [[ -n "${current}" ]] && ! newer "${version}" "${current}"
then
  echo "${token}: ${current} is current (newest release: ${version})" >&2
  exit 0
fi

name="VisKey-${version}-macOS.dmg"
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
verify_dmg "${work}/${name}" "${version}"
rm -rf "${work}"

bash "${root}/scripts/render_cask.sh" "${token}" "${version}" "${sha}" >&2
echo "${token} ${version}"
