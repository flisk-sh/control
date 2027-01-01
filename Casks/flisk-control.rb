# brew tap flisk-sh/control https://github.com/flisk-sh/control
# brew trust flisk-sh/control
# brew install --cask flisk-control
cask "flisk-control" do
  version :latest
  sha256 :no_check

  url "https://github.com/flisk-sh/control/releases/latest/download/Flisk-Control-macOS.dmg"
  name "Flisk Control"
  desc "Flisk Control for the Mac"
  homepage "https://github.com/flisk-sh/control"

  app "Flisk Control.app"

  # We pay Apple no signing fee: without this the Mac stops the app at its first opening.
  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/Flisk Control.app"], sudo: false
  end
end
