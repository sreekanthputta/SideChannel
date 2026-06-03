import SwiftUI

struct SettingsView: View {
    @Bindable var config: AppConfig
    var onAudioChange: (() -> Void)?

    var body: some View {
        Form {
            Section("Transcription") {
                Picker("Adapter", selection: $config.transcriptionAdapter) {
                    Text("Groq").tag("groq")
                    Text("SAP AI Core").tag("sap_ai_core")
                }

                if config.transcriptionAdapter == "groq" {
                    SecureField("Groq API Key", text: $config.groqApiKey)
                } else {
                    TextField("SAP AI Core Credentials (JSON)", text: $config.sapCredentials, axis: .vertical)
                        .lineLimit(3...6)
                }

                TextField("Language", text: $config.language)
                    .frame(width: 60)
            }

            Section("LLM") {
                Picker("Adapter", selection: $config.llmAdapter) {
                    Text("Groq").tag("groq")
                    Text("SAP AI Core").tag("sap_ai_core")
                }

                TextField("Model", text: $config.llmModel)
            }

            Section("Audio") {
                Slider(value: $config.silenceThreshold, in: 20...2000, step: 10) {
                    Text("Silence gap: \(Int(config.silenceThreshold))ms")
                }

                Slider(value: $config.noiseGate, in: 0.001...0.1, step: 0.001) {
                    Text("Noise gate: \(String(format: "%.3f", config.noiseGate))")
                }
                .help("Audio below this RMS level is treated as silence. Raise to filter static noise.")

                Slider(value: $config.audioPadding, in: 0...2, step: 0.1) {
                    Text("Audio padding: \(String(format: "%.1f", config.audioPadding))s")
                }
                .help("Extra audio before and after detected speech to avoid clipping starts/ends of words.")
            }

            Section("About") {
                Text("SideChannel v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 520)
        .padding()
        .onDisappear { config.save() }
        .onChange(of: config.groqApiKey) { _, _ in config.save() }
        .onChange(of: config.sapCredentials) { _, _ in config.save() }
        .onChange(of: config.transcriptionAdapter) { _, _ in config.save() }
        .onChange(of: config.llmAdapter) { _, _ in config.save() }
        .onChange(of: config.llmModel) { _, _ in config.save() }
        .onChange(of: config.language) { _, _ in config.save() }
        .onChange(of: config.silenceThreshold) { _, _ in config.save(); onAudioChange?() }
        .onChange(of: config.noiseGate) { _, _ in config.save(); onAudioChange?() }
        .onChange(of: config.audioPadding) { _, _ in config.save(); onAudioChange?() }
    }
}
