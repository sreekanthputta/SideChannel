import SwiftUI

struct TranscriptView: View {
    let entries: [TranscriptEntry]
    var onRetry: ((UUID) -> Void)?

    private var startTime: Date {
        entries.first?.timestamp ?? Date()
    }

    @State private var isAtBottom = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(entries) { entry in
                        if entry.isFailed {
                            failedRow(entry)
                        } else {
                            normalRow(entry)
                        }
                    }
                    Color.clear.frame(height: 1).id("transcript-bottom")
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding()
            }
            .onChange(of: entries.count) {
                guard isAtBottom else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("transcript-bottom", anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private func normalRow(_ entry: TranscriptEntry) -> some View {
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

    @ViewBuilder
    private func failedRow(_ entry: TranscriptEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(entry.relativeTime(from: startTime))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 55, alignment: .leading)

            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text("Transcription failed")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fontWeight(.semibold)

                Text(entry.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                onRetry?(entry.id)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Retry transcription")
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(Color.red.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .id(entry.id)
    }
}
