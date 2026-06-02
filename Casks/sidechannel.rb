cask "sidechannel" do
  version "1.1.0"
  sha256 "d0f025c4a37e97a5d064d843b4f18364ec926f0979fba099d79501cc9e0d9173"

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
