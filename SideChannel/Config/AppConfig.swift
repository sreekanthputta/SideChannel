import Foundation

@Observable
final class AppConfig {
    var transcriptionAdapter = "groq"
    var llmAdapter = "groq"
    var groqApiKey = ""
    var sapCredentials = ""
    var language = "en"
    var llmModel = "llama-3.3-70b-versatile"
    var silenceThreshold: Double = 500
    var noiseGate: Double = 0.01
    var audioPadding: Double = 0.3

    private let configURL: URL

    init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sidechannel")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        configURL = dir.appendingPathComponent("config.json")
        load()
        loadFromEnvironment()
    }

    func load() {
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        if let t = json["transcriptionAdapter"] as? String { transcriptionAdapter = t }
        if let l = json["llmAdapter"] as? String { llmAdapter = l }
        if let k = json["groqApiKey"] as? String { groqApiKey = k }
        if let s = json["sapCredentials"] as? String { sapCredentials = s }
        if let lang = json["language"] as? String { language = lang }
        if let m = json["llmModel"] as? String { llmModel = m }
        if let st = json["silenceThreshold"] as? Double { silenceThreshold = st }
        if let ng = json["noiseGate"] as? Double { noiseGate = ng }
        if let ap = json["audioPadding"] as? Double { audioPadding = ap }
    }

    func save() {
        let json: [String: Any] = [
            "transcriptionAdapter": transcriptionAdapter,
            "llmAdapter": llmAdapter,
            "groqApiKey": groqApiKey,
            "sapCredentials": sapCredentials,
            "language": language,
            "llmModel": llmModel,
            "silenceThreshold": silenceThreshold,
            "noiseGate": noiseGate,
            "audioPadding": audioPadding
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: .prettyPrinted) else { return }
        try? data.write(to: configURL)
    }

    private func loadFromEnvironment() {
        if let key = ProcessInfo.processInfo.environment["GROQ_API_KEY"], !key.isEmpty {
            groqApiKey = key
        }
        if let creds = ProcessInfo.processInfo.environment["SAP_AI_CORE_KEY"], !creds.isEmpty {
            sapCredentials = creds
        }
    }

    var isConfigured: Bool {
        switch transcriptionAdapter {
        case "groq": return !groqApiKey.isEmpty
        case "sap_ai_core": return !sapCredentials.isEmpty
        default: return false
        }
    }

    private var cachedSpeech: (any SpeechAdapter)?
    private var cachedLLM: (any LLMAdapter)?
    private var cachedSpeechKey = ""
    private var cachedLLMKey = ""

    func warmupAdapters() async {
        if let sap = makeSpeechAdapter() as? SAPAICoreWhisperAdapter {
            await sap.warmup()
        }
        if let sap = makeLLMAdapter() as? SAPAICoreLLMAdapter {
            await sap.warmup()
        }
    }

    func makeSpeechAdapter() -> (any SpeechAdapter)? {
        let key = "\(transcriptionAdapter)|\(groqApiKey)|\(sapCredentials)"
        if key == cachedSpeechKey, let cached = cachedSpeech { return cached }
        let adapter: (any SpeechAdapter)?
        switch transcriptionAdapter {
        case "groq": adapter = GroqWhisperAdapter(apiKey: groqApiKey)
        case "sap_ai_core": adapter = try? SAPAICoreWhisperAdapter(credentialsJson: sapCredentials)
        default: adapter = nil
        }
        cachedSpeech = adapter
        cachedSpeechKey = key
        return adapter
    }

    func makeLLMAdapter() -> (any LLMAdapter)? {
        let key = "\(llmAdapter)|\(groqApiKey)|\(sapCredentials)|\(llmModel)"
        if key == cachedLLMKey, let cached = cachedLLM { return cached }
        let adapter: (any LLMAdapter)?
        switch llmAdapter {
        case "groq": adapter = GroqLLMAdapter(apiKey: groqApiKey, model: llmModel)
        case "sap_ai_core": adapter = try? SAPAICoreLLMAdapter(credentialsJson: sapCredentials, model: llmModel)
        default: adapter = nil
        }
        cachedLLM = adapter
        cachedLLMKey = key
        return adapter
    }
}
