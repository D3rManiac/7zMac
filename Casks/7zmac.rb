# Homebrew cask for 7zMac. version and sha256 are updated by scripts/release-signed.sh.
#
#   brew tap D3rManiac/7zmac https://github.com/D3rManiac/7zMac
#   brew install --cask 7zmac
cask "7zmac" do
  version "1.0.4"
  sha256 "879dce96311a1f65b03e0cbbaf10b1e45c1560a689d0f221244935117784aac5"

  url "https://github.com/D3rManiac/7zMac/releases/download/v#{version}/7zMac-#{version}-arm64.dmg"
  name "7zMac"
  desc "Graphical file manager for 7-Zip archives"
  homepage "https://github.com/D3rManiac/7zMac"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "7zMac.app"

  zap trash: [
    "~/Library/Caches/io.github.sevenzipmac",
    "~/Library/HTTPStorages/io.github.sevenzipmac",
    "~/Library/Preferences/io.github.sevenzipmac.plist",
  ]
end
