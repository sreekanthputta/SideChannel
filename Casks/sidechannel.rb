cask "sidechannel" do
  version "1.10.0"
  sha256 "3d8e6f4d45e781d70c09527da9322c1a1c05e0cfa928ce9be905e2989492cd6e"

  token = `/opt/homebrew/bin/gh auth token --hostname github.concur.com 2>/dev/null`.strip
  json = `/usr/bin/curl -sH "Authorization: token #{token}" "https://github.concur.com/api/v3/repos/sreekanth-putta/SideChannel/releases/tags/v#{version}"`
  asset_id = JSON.parse(json)["assets"].find { |a| a["name"] == "SideChannel.tar.gz" }["id"] rescue nil

  url "https://github.concur.com/api/v3/repos/sreekanth-putta/SideChannel/releases/assets/#{asset_id}",
      header: ["Authorization: token #{token}", "Accept: application/octet-stream"]
  name "SideChannel"
  desc "Multi-channel meeting transcription with AI chat for macOS"
  homepage "https://github.concur.com/sreekanth-putta/SideChannel"

  app "SideChannel.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-rd", "com.apple.quarantine", "#{appdir}/SideChannel.app"]
  end

  zap trash: [
    "~/.sidechannel",
  ]
end
