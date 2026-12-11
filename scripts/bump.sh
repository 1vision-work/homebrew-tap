#!/usr/bin/env bash
# Functions run in if-conditions and $(...) on purpose; each one checks its own errors.
# shellcheck disable=SC2310,SC2311
# Brings the VisKey casks up to date with the GitHub releases of 1vision-work/VisKey.
#
#   viskey@beta  newest release that has its macOS .dmg, pre-release or not
#   viskey       newest stable (non pre-release) release that has its macOS .dmg;
#                Casks/viskey.rb is created the first time a stable release exists
#
# A cask only moves forward (Homebrew's version order), and the sha256 is computed from the
# downloaded .dmg (checked against the digest GitHub shows for the file, when it shows one).
# Prints the casks it changed on stdout ("viskey@beta 1.1.0-beta.8"), one per line.
# Needs: gh (GH_TOKEN), jq, curl, shasum, brew.
set -euo pipefail

repo="${VISKEY_REPO:-1vision-work/VisKey}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
releases="$(gh api "repos/${repo}/releases?per_page=50")"

# newest_tag <stable_only:0|1>: newest published release whose macOS .dmg is fully uploaded.
newest_tag()
{
  jq -r --arg stable "$1" '
    [ .[]
      | select(.draft | not)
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

bump()
{ # bump <token> <stable_only>
  local token="$1" tag version current name url digest sha tmp
  tag="$(newest_tag "$2")"
  if [[ -z "${tag}" ]]
  then
    echo "${token}: no release with a macOS .dmg yet" >&2
    return 0
  fi
  version="${tag#v}"
  current="$(current_version "${token}")"
  if [[ -n "${current}" ]] && ! newer "${version}" "${current}"
  then
    echo "${token}: ${current} is current (newest release: ${version})" >&2
    return 0
  fi

  name="VisKey-${version}-macOS.dmg"
  url="https://github.com/${repo}/releases/download/${tag}/${name}"
  tmp="$(mktemp -d)"
  curl -fsSL --retry 3 -o "${tmp}/${name}" "${url}"
  sha="$(shasum -a 256 "${tmp}/${name}" | cut -d' ' -f1)"
  rm -rf "${tmp}"
  digest="$(jq -r --arg tag "${tag}" --arg name "${name}" \
    '.[] | select(.tag_name == $tag) | .assets[] | select(.name == $name) | .digest // empty' <<<"${releases}")"
  if [[ -n "${digest}" && "${digest}" != "sha256:${sha}" ]]
  then
    echo "${token}: downloaded ${name} has sha256 ${sha}, GitHub lists ${digest}: not updating" >&2
    return 1
  fi

  bash "${root}/scripts/render_cask.sh" "${token}" "${version}" "${sha}" >&2
  echo "${token} ${version}"
}

bump "viskey@beta" 0
bump "viskey" 1
