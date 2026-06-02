cask "sidechannel" do
  version "1.0.0"
  sha256 "7441e96bd847b1d2ececb52ed0a3e1c33cb94e5cc5fb4edbfbd7fec2d915dd6b"

  url "https://github.concur.com/sreekanth-putta/SideChannel/releases/download/v#{version}/SideChannel.tar.gz",
      header: "Authorization: token #{ENV.fetch('HOMEBREW_GITHUB_ENTERPRISE_TOKEN')}"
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
