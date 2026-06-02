import SwiftUI

@main
struct SideChannelApp: App {
    @State private var config = AppConfig()
    @State private var manager: ChannelManager?

    var body: some Scene {
        MenuBarExtra("SideChannel", systemImage: "waveform.badge.mic") {
            if let manager {
                MenuBarView(manager: manager)
            }
        }
        .menuBarExtraStyle(.window)
    }

    init() {
        let cfg = AppConfig()
        _config = State(initialValue: cfg)
        _manager = State(initialValue: ChannelManager(config: cfg))
    }
}
