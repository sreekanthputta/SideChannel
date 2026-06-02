import SwiftUI

struct SettingsView: View {
    @Bindable var config: AppConfig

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

                if config.llmAdapter == "groq" {
                    TextField("Model", text: $config.llmModel)
                }
            }

            Section("Audio") {
                Slider(value: $config.silenceThreshold, in: 200...2000, step: 100) {
                    Text("Silence gap: \(Int(config.silenceThreshold))ms")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 400)
        .padding()
        .onDisappear { config.save() }
        .onChange(of: config.groqApiKey) { _, _ in config.save() }
        .onChange(of: config.sapCredentials) { _, _ in config.save() }
        .onChange(of: config.transcriptionAdapter) { _, _ in config.save() }
        .onChange(of: config.llmAdapter) { _, _ in config.save() }
        .onChange(of: config.llmModel) { _, _ in config.save() }
        .onChange(of: config.language) { _, _ in config.save() }
        .onChange(of: config.silenceThreshold) { _, _ in config.save() }
    }
}
