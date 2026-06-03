import SwiftUI

struct TeamsImportView: View {
    var manager: ChannelManager
    @State private var url = ""
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste the Teams recording URL")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("https://sapnam-my.sharepoint.com/...", text: $url)
                .textFieldStyle(.roundedBorder)
                .disabled(isImporting)
                .onSubmit { if !url.trimmingCharacters(in: .whitespaces).isEmpty && !isImporting { startImport() } }

            if isImporting {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Fetching transcript... a browser will open.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(4)
            }

            HStack {
                Spacer()

                Button("Import") {
                    startImport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || isImporting)
            }
        }
        .padding()
        .frame(minWidth: 380)
    }

    private func startImport() {
        errorMessage = nil
        isImporting = true

        Task {
            do {
                try await manager.importTeamsMeeting(url: url.trimmingCharacters(in: .whitespaces))
                await MainActor.run {
                    // Close the import window
                    NSApp.keyWindow?.close()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isImporting = false
                }
            }
        }
    }
}
