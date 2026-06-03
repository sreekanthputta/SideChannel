cask "sidechannel" do
  version "1.11.1"
  sha256 "647a93200d7e154123e8cb6ff3a698a00756dacaf8fa345459ed2c5eda55cd3a"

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
