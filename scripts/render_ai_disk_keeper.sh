#!/usr/bin/env bash
# Writes Casks/ai-disk-keeper.rb for AI Disk Keeper (macOS) from one template, so a change to the
# cask (zap paths, caveats...) is made here and the file rendered again.
#
#   scripts/render_ai_disk_keeper.sh ai-disk-keeper 1.0.0 <sha256>
set -euo pipefail

token="${1:?token: ai-disk-keeper}"
version="${2:?version, without the leading v}"
sha256="${3:?sha256 of AI-Disk-Keeper-<version>.dmg}"

[[ "${token}" == "ai-disk-keeper" ]] || {
  echo "unknown token ${token}" >&2; exit 2
}
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "bad version ${version}" >&2; exit 1
}
[[ "${sha256}" =~ ^[0-9a-f]{64}$ ]] || {
  echo "bad sha256 ${sha256}" >&2; exit 1
}

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "${root}/Casks"
cat >"${root}/Casks/${token}.rb" <<EOT
cask "${token}" do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/datntpro/ai-disk-keeper/releases/download/v#{version}/AI-Disk-Keeper-#{version}.dmg"
  name "AI Disk Keeper"
  desc "Finds and safely cleans disk space used by AI coding tools"
  homepage "https://github.com/datntpro/ai-disk-keeper"

  # Only v<X.Y.Z> tags count: the Windows releases use win-v* tags, and a published Windows release
  # can be GitHub's "latest". Drafts and pre-releases are skipped.
  livecheck do
    url :url
    regex(/^v(\d+(?:\.\d+)+)$/i)
    strategy :github_releases do |json, regex|
      json.filter_map do |release|
        next if release["draft"] || release["prerelease"]

        release["tag_name"]&.[](regex, 1)
      end
    end
  end

  depends_on macos: :sonoma

  app "AI Disk Keeper.app"

  uninstall quit: "io.github.datntpro.aidiskkeeper"

  zap trash: [
    "~/Library/Application Support/AIDiskKeeper",
    "~/Library/Caches/io.github.datntpro.aidiskkeeper",
    "~/Library/HTTPStorages/io.github.datntpro.aidiskkeeper",
    "~/Library/HTTPStorages/io.github.datntpro.aidiskkeeper.binarycookies",
    "~/Library/Preferences/io.github.datntpro.aidiskkeeper.plist",
    "~/Library/Saved Application State/io.github.datntpro.aidiskkeeper.savedState",
  ]

  caveats <<~EOS
    For full coverage, allow AI Disk Keeper in
      System Settings > Privacy & Security > Full Disk Access
    and open it again. It works without, with less coverage.

    If you installed its command-line tool from the app, the \`~/.local/bin/adk\` symlink is
    not removed by \`brew uninstall\`; delete it by hand. Turn off "Open at login" in the app
    before uninstalling.
  EOS
end
EOT
echo "wrote Casks/${token}.rb (${version})"
