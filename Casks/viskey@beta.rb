cask "viskey@beta" do
  version "1.1.0-beta.7"
  sha256 "1b116e5cb946cf35d708e94f8a401ad7a12a11277c7f966c8f6c83648c7baae1"

  url "https://github.com/1vision-work/VisKey/releases/download/v#{version}/VisKey-#{version}-macOS.dmg"
  name "VisKey"
  desc "Vietnamese input method (Telex and VNI)"
  homepage "https://github.com/1vision-work/VisKey"

  livecheck do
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
  end

  auto_updates true
  conflicts_with cask: "viskey"
  depends_on :macos

  app "VisKey.app"

  uninstall quit: "org.viskey.inputmethod"

  # The login item (Settings > Launch at login) is a LaunchAgent the app writes. It is removed by
  # zap only, so a reinstall or `brew upgrade --greedy` keeps the user's choice.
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

    If "Launch at login" is on, a plain `brew uninstall` keeps that login item
    (it then fails quietly at each login). Turn the option off first, or use
    `brew uninstall --cask --zap viskey@beta` to remove it with the settings.
  EOS
end
