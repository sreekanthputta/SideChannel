import SwiftUI

struct TranscriptView: View {
    let entries: [TranscriptEntry]

    private var startTime: Date {
        entries.first?.timestamp ?? Date()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(entry.relativeTime(from: startTime))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 55, alignment: .leading)

                            Image(systemName: entry.speaker.icon)
                                .font(.caption)
                                .foregroundStyle(entry.speaker == .me ? .blue : .orange)
                                .frame(width: 16)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.speaker.label)
                                    .font(.caption2)
                                    .foregroundStyle(entry.speaker == .me ? .blue : .orange)
                                    .fontWeight(.semibold)

                                Text(entry.text)
                                    .font(.body)
                                    .textSelection(.enabled)
                            }
                        }
                        .id(entry.id)
                    }
                }
                .padding()
            }
            .onChange(of: entries.count) {
                if let last = entries.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }
}
