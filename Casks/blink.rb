cask "blink" do
  version "1.2.1"
  sha256 "6592100551312e790aa83d92791930e37f41a0eb81afb43717535e53dcf6aa0c"

  url "https://github.com/balshaansingh29/Blink/releases/download/v#{version}/Blink-v#{version}.dmg"
  name "Blink"
  desc "Menu bar utility that keeps your display awake while you're looking or nearby"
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
