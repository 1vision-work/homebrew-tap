#!/usr/bin/env bash
# Writes Casks/<token>.rb for VisKey. Both casks come from this one template, so a change to the
# cask (zap paths, caveats...) is made here, then both files are rendered again.
#
#   scripts/render_cask.sh viskey@beta 1.1.0-beta.7 <sha256>   # newest release, pre-release or not
#   scripts/render_cask.sh viskey      1.1.0        <sha256>   # newest stable release only
set -euo pipefail

token="${1:?token: viskey or viskey@beta}"
version="${2:?version, without the leading v}"
sha256="${3:?sha256 of VisKey-<version>-macOS.dmg}"

case "${token}" in
  viskey)
    other="viskey@beta"
    # Default GithubReleases behaviour: drafts and pre-releases are skipped.
    livecheck='  livecheck do
    url :url
    strategy :github_latest
  end'
    ;;
  viskey@beta)
    other="viskey"
    # Pre-releases count too, so the beta cask also moves to a stable release when it is newer.
    livecheck='  livecheck do
    url :url
    regex(/^v?(\d+(?:\.\d+)+(?:-[0-9A-Za-z.]+)?)$/i)
    strategy :github_releases do |json, regex|
      json.map do |release|
        next if release["draft"]

        match = release["tag_name"]&.match(regex)
        next if match.blank?

        match[1]
      end
    end
  end'
    ;;
  *)
    echo "unknown token ${token}" >&2; exit 2
    ;;
esac

[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || {
  echo "bad version ${version}" >&2; exit 1
}
[[ "${sha256}" =~ ^[0-9a-f]{64}$ ]] || {
  echo "bad sha256 ${sha256}" >&2; exit 1
}
if [[ "${token}" == viskey && "${version}" == *-* ]]
then
  echo "the viskey cask is for stable releases only (got ${version})" >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "${root}/Casks"
cat >"${root}/Casks/${token}.rb" <<EOF
cask "${token}" do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/1vision-work/VisKey/releases/download/v#{version}/VisKey-#{version}-macOS.dmg"
  name "VisKey"
  desc "Vietnamese input method (Telex and VNI)"
  homepage "https://github.com/1vision-work/VisKey"

${livecheck}

  auto_updates true
  conflicts_with cask: "${other}"
  depends_on :macos

  app "VisKey.app"

  uninstall quit: "org.viskey.inputmethod"

  # The login item (Settings > Launch at login) is a LaunchAgent the app writes. It is removed by
  # zap only, so a reinstall or \`brew upgrade --greedy\` keeps the user's choice.
  zap launchctl: "org.viskey.inputmethod",
      trash:     [
        "~/Library/Caches/org.viskey.inputmethod",
        "~/Library/HTTPStorages/org.viskey.inputmethod",
        "~/Library/HTTPStorages/org.viskey.inputmethod.binarycookies",
        "~/Library/LaunchAgents/org.viskey.inputmethod.plist",
        "~/Library/Preferences/org.viskey.inputmethod.plist",
        "~/Library/Saved Application State/org.viskey.inputmethod.savedState",
      ]

  caveats <<~EOS
    VisKey types by watching the keyboard, so macOS must allow it first:
      System Settings > Privacy & Security > Accessibility > VisKey
    If macOS also lists VisKey under Privacy & Security > Input Monitoring, switch it on there too.

    If VisKey stops reacting to keys after an update while the switch is still on,
    reset the permission and open VisKey again:
      tccutil reset Accessibility org.viskey.inputmethod
      open -a VisKey

    If "Launch at login" is on, a plain \`brew uninstall\` keeps that login item
    (it then fails quietly at each login). Turn the option off first, or use
    \`brew uninstall --cask --zap ${token}\` to remove it with the settings.
  EOS
end
EOF
echo "wrote Casks/${token}.rb (${version})"
