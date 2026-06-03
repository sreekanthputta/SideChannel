import SwiftUI

struct SettingsView: View {
    @Bindable var config: AppConfig
    var onAudioChange: (() -> Void)?

    private var silenceLabel: String { "Silence gap: \(Int(config.silenceThreshold))ms" }
    private var noiseGateLabel: String { String(format: "Noise gate: %.3f", config.noiseGate) }
    private var paddingLabel: String { String(format: "Audio padding: %.1fs", config.audioPadding) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GroupBox("Transcription") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Adapter")
                            Spacer()
                            Picker("", selection: $config.transcriptionAdapter) {
                                Text("Groq").tag("groq")
                                Text("SAP AI Core").tag("sap_ai_core")
                            }
                            .labelsHidden()
                            .frame(width: 160)
                        }

                        if config.transcriptionAdapter == "groq" {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("API Key").font(.caption).foregroundStyle(.secondary)
                                SecureField("", text: $config.groqApiKey)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Credentials (JSON)").font(.caption).foregroundStyle(.secondary)
                                TextField("", text: $config.sapCredentials, axis: .vertical)
                                    .textFieldStyle(.roundedBorder)
                                    .lineLimit(3...6)
                            }
                        }

                        HStack {
                            Text("Language")
                            Spacer()
                            TextField("", text: $config.language)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                        }
                    }
                    .padding(.vertical, 4)
                }

                GroupBox("LLM") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Adapter")
                            Spacer()
                            Picker("", selection: $config.llmAdapter) {
                                Text("Groq").tag("groq")
                                Text("SAP AI Core").tag("sap_ai_core")
                            }
                            .labelsHidden()
                            .frame(width: 160)
                        }

                        HStack {
                            Text("Model")
                            Spacer()
                            TextField("", text: $config.llmModel)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 250)
                        }
                    }
                    .padding(.vertical, 4)
                }

                GroupBox("Audio") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(silenceLabel).font(.caption)
                            Slider(value: $config.silenceThreshold, in: 20...2000, step: 10)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(noiseGateLabel).font(.caption)
                            Slider(value: $config.noiseGate, in: 0.001...0.1, step: 0.001)
                        }
                        .help("Audio below this RMS level is treated as silence.")

                        VStack(alignment: .leading, spacing: 4) {
                            Text(paddingLabel).font(.caption)
                            Slider(value: $config.audioPadding, in: 0...2, step: 0.1)
                        }
                        .help("Extra audio before/after speech to avoid clipping.")
                    }
                    .padding(.vertical, 4)
                }

                Text("SideChannel v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            .padding()
        }
        .frame(width: 450, height: 520)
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
