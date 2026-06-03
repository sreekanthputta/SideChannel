import SwiftUI

struct MenuBarView: View {
    @Bindable var manager: ChannelManager
    @State private var showingAppPicker = false
    @State private var tick = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SideChannel")
                .font(.headline)
                .padding(.bottom, 4)

            Divider()

            // Active channels
            if manager.channels.isEmpty {
                Text("No active channels")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            } else {
                ForEach(manager.channels) { channel in
                    HStack(spacing: 6) {
                        Button {
                            manager.focusChannel(channel)
                        } label: {
                            HStack {
                                Image(systemName: "app.fill")
                                    .frame(width: 16)
                                Text(channel.name)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if channel.meetingError != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help(channel.meetingError ?? "")
                        } else {
                            Button {
                                manager.toggleMeetingMute(channel: channel)
                            } label: {
                                Image(systemName: channel.isMeetingMuted ? "speaker.slash.fill" : "speaker.fill")
                                    .foregroundStyle(channel.isMeetingMuted ? .red : .primary)
                            }
                            .buttonStyle(.plain)
                            .help(channel.isMeetingMuted ? "Unmute meeting" : "Mute meeting")
                        }

                        if channel.micError != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help(channel.micError ?? "")
                        } else {
                            Button {
                                manager.toggleMicMute(channel: channel)
                            } label: {
                                Image(systemName: channel.isMicMuted ? "mic.slash.fill" : "mic.fill")
                                    .foregroundStyle(channel.isMicMuted ? .red : .primary)
                            }
                            .buttonStyle(.plain)
                            .help(channel.isMicMuted ? "Unmute mic" : "Mute mic")
                        }
                    }
                    .font(.caption)
                }
            }

            Divider()

            // History
            Text("History")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(manager.sessionStore.sessions) { session in
                        HStack(spacing: 6) {
                            Button {
                                manager.openSession(session)
                            } label: {
                                HStack {
                                    Image(systemName: "doc.text")
                                        .frame(width: 14)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(session.name)
                                            .lineLimit(1)
                                        let _ = tick
                                        Text(session.createdAt.relativeString)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                manager.sessionStore.delete(id: session.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete session")
                        }
                        .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(CGFloat(manager.sessionStore.sessions.count) * 30, 250))

            Divider()

            // Add channel
            Button("Add Meeting Channel...") {
                showingAppPicker = true
            }

            Button("Import Teams Meeting...") {
                manager.showTeamsImport()
            }

            Divider()

            Button("Settings...") {
                manager.showSettings()
            }

            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .padding()
        .frame(width: 220)
        .popover(isPresented: $showingAppPicker) {
            AppPickerView(manager: manager, isPresented: $showingAppPicker)
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            tick.toggle()
        }
    }
}

struct AppPickerView: View {
    @Bindable var manager: ChannelManager
    @Binding var isPresented: Bool
    @State private var apps = RunningApp.running()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Select Application")
                .font(.headline)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(apps) { app in
                        Button {
                            manager.addAppChannel(app: app)
                            isPresented = false
                        } label: {
                            HStack {
                                if let icon = app.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                }
                                Text(app.name)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(maxHeight: 300)

            Button("Refresh") { apps = RunningApp.running() }
                .font(.caption)
        }
        .padding()
        .frame(width: 250)
    }
}
