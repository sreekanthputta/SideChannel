import SwiftUI

struct ChannelWindow: View {
    @Bindable var channel: Channel
    let onChat: (Channel, String) -> Void
    let onMeetingMute: () -> Void
    let onMicMute: () -> Void
    let onSystemAudio: () -> Void
    let onRetry: (UUID) -> Void
    let onClose: () -> Void
    @State private var isPinned = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                Text(channel.name)
                    .font(.headline)

                Spacer()

                // Meeting audio controls
                HStack(spacing: 4) {
                    Image(systemName: "person.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let err = channel.meetingError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(err)
                    } else {
                        AudioLevelView(level: channel.meetingLevel)
                            .frame(width: 40, height: 4)
                    }
                    Button(action: onMeetingMute) {
                        Image(systemName: channel.isMeetingMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(channel.isMeetingMuted ? .red : .green)
                    }
                    .buttonStyle(.plain)
                    .help("Mute/unmute meeting audio")

                    Button(action: onSystemAudio) {
                        Image(systemName: channel.useSystemAudio ? "globe" : "macwindow")
                            .foregroundStyle(channel.useSystemAudio ? .blue : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(channel.useSystemAudio ? "System audio mode (click to switch to app-only)" : "App audio mode (click to switch to system audio)")
                }

                // Mic controls
                HStack(spacing: 4) {
                    Image(systemName: "mic.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let err = channel.micError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(err)
                    } else {
                        AudioLevelView(level: channel.micLevel)
                            .frame(width: 40, height: 4)
                    }
                    Button(action: onMicMute) {
                        Image(systemName: channel.isMicMuted ? "mic.slash.fill" : "mic.fill")
                            .foregroundStyle(channel.isMicMuted ? .red : .green)
                    }
                    .buttonStyle(.plain)
                    .help("Mute/unmute your mic in this meeting")
                }

                Button {
                    isPinned.toggle()
                    if let window = NSApp.keyWindow {
                        window.level = isPinned ? .floating : .normal
                    }
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                        .rotationEffect(.degrees(isPinned ? 0 : 45))
                }
                .buttonStyle(.plain)
                .help(isPinned ? "Unpin window" : "Pin window on top")

                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            // Split: Transcript | Chat
            HSplitView {
                TranscriptView(entries: channel.transcript, onRetry: onRetry)
                    .frame(minWidth: 250)

                ChatView(channel: channel) { message in
                    onChat(channel, message)
                }
                .frame(minWidth: 250)
            }
        }
        .frame(minWidth: 600, minHeight: 400)
    }
}

struct AudioLevelView: View {
    let level: Float

    var body: some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.secondary.opacity(0.2))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(levelColor)
                        .frame(width: geo.size.width * CGFloat(min(1, level * 5)))
                }
        }
    }

    private var levelColor: Color {
        if level > 0.6 { return .red }
        if level > 0.3 { return .yellow }
        return .green
    }
}
