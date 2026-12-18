cask "ai-disk-keeper" do
  version "1.0.1"
  sha256 "4012f5fa0456e86b2675fe18150d41979cde001a30124c8c16007e8b61529982"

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

    If you installed its command-line tool from the app, the `~/.local/bin/adk` symlink is
    not removed by `brew uninstall`; delete it by hand. Turn off "Open at login" in the app
    before uninstalling.
  EOS
end
