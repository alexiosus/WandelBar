cask "wandelbar" do
  version "0.3.0"
  sha256 "09e56cb69c341a9f4109c5ba0076eedfdb73a38fa1c04fe98343fe74c6db6404"

  url "https://github.com/alexiosus/WandelBar/releases/download/v#{version}/WandelBar-#{version}-macOS-arm64.dmg"
  name "WandelBar"
  desc "Customize the macOS menu bar with blur, color and textures"
  homepage "https://github.com/alexiosus/WandelBar"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "WandelBar.app"
end
