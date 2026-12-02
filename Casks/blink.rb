cask "blink" do
  version "1.0"
  sha256 "8b577c7cfd4c91d25536f6c2e70988907caa072938f3f69fbd7f83be5030d542"

  url "https://github.com/balshaansingh29/Blink/releases/download/v#{version}/Blink-v#{version}.dmg"
  name "Blink"
  desc "Menu bar utility that keeps your display awake only while you're looking at it"
  homepage "https://github.com/balshaansingh29/Blink"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Blink.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Blink.app"],
                   must_succeed: false
  end

  uninstall quit: "app.blink.Blink"

  zap trash: [
    "~/Library/Preferences/app.blink.Blink.plist",
  ]
end
