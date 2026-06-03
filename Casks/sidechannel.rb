cask "sidechannel" do
  version "1.9.0"
  sha256 "ee7ed4a1f5727e3c7089da9723988e442584dc09a7e6d07dc85b5222c0798075"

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
