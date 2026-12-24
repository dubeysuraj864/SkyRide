import Foundation

enum LLMProvider: String, CaseIterable, Identifiable {
    case none = "Local Only"
    case gemini = "Gemini"
    case openai = "OpenAI"
    case ollama = "Ollama (Local)"

    var id: String { rawValue }

    var defaultModel: String {
        switch self {
        case .none: return ""
        case .gemini: return "gemini-3-flash-preview"
        case .openai: return "gpt-4o-mini"
        case .ollama: return "qwen2.5:3b"
        }
    }
}

@MainActor
final class SkySettings: ObservableObject {
    static let shared = SkySettings()

    private enum Keys {
        static let provider = "skyride.llm.provider"
        static let apiKey = "skyride.llm.apiKey"
        static let model = "skyride.llm.model"
        static let ollamaURL = "skyride.llm.ollamaURL"
        static let continuousListening = "skyride.voice.continuousListening"
        static let voiceThreshold = "skyride.voice.threshold"
        static let silenceTimeout = "skyride.voice.silenceTimeout"
        static let defaultsVersion = "skyride.voice.defaultsVersion"
        static let speakReplies = "skyride.voice.speakReplies"
        static let geminiTTSVoice = "skyride.voice.geminiTTSVoice"
        static let defaultBrowser = "skyride.browser.default"
        static let preferLLM = "skyride.llm.preferLLM"
        static let confirmActions = "skyride.safety.confirmActions"
    }

    @Published var provider: LLMProvider {
        didSet {
            UserDefaults.standard.set(provider.rawValue, forKey: Keys.provider)
            if model.isEmpty {
                model = provider.defaultModel
            }
        }
    }

    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: Keys.apiKey) }
    }

    @Published var model: String {
        didSet { UserDefaults.standard.set(model, forKey: Keys.model) }
    }

    @Published var ollamaURL: String {
        didSet { UserDefaults.standard.set(ollamaURL, forKey: Keys.ollamaURL) }
    }

    /// Always-on hands-free listening with voice-activity threshold.
    @Published var continuousListening: Bool {
        didSet { UserDefaults.standard.set(continuousListening, forKey: Keys.continuousListening) }
    }

    /// Normalized RMS threshold (0.05 ... 0.70) above which speech triggers capture.
    @Published var voiceThreshold: Double {
        didSet { UserDefaults.standard.set(voiceThreshold, forKey: Keys.voiceThreshold) }
    }

    /// Seconds of silence after speech before executing the captured command.
    @Published var silenceTimeout: Double {
        didSet { UserDefaults.standard.set(silenceTimeout, forKey: Keys.silenceTimeout) }
    }

    @Published var speakReplies: Bool {
        didSet { UserDefaults.standard.set(speakReplies, forKey: Keys.speakReplies) }
    }

    /// Gemini TTS female voice matching Freya ("Sulafat" default).
    @Published var geminiTTSVoice: String {
        didSet { UserDefaults.standard.set(geminiTTSVoice, forKey: Keys.geminiTTSVoice) }
    }

    var effectiveGeminiKey: String {
        let env = ProcessInfo.processInfo.environment
        if provider == .gemini && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return env["GEMINI_API_KEY"] ?? env["GOOGLE_API_KEY"] ?? ""
    }

    @Published var defaultBrowser: String {
        didSet { UserDefaults.standard.set(defaultBrowser, forKey: Keys.defaultBrowser) }
    }

    @Published var preferLLM: Bool {
        didSet { UserDefaults.standard.set(preferLLM, forKey: Keys.preferLLM) }
    }

    /// When off (default), execute commands immediately without asking "yes / no".
    @Published var confirmActions: Bool {
        didSet { UserDefaults.standard.set(confirmActions, forKey: Keys.confirmActions) }
    }

    var effectiveAPIKey: String {
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let env = ProcessInfo.processInfo.environment
        switch provider {
        case .gemini:
            return env["GEMINI_API_KEY"] ?? env["GOOGLE_API_KEY"] ?? ""
        case .openai:
            return env["OPENAI_API_KEY"] ?? ""
        case .ollama, .none:
            return ""
        }
    }

    var hasConfiguredLLM: Bool {
        switch provider {
        case .none: return false
        case .ollama: return !ollamaURL.isEmpty
        case .gemini, .openai: return !effectiveAPIKey.isEmpty
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        let savedProvider = defaults.string(forKey: Keys.provider).flatMap(LLMProvider.init(rawValue:)) ?? .ollama
        self.provider = savedProvider
        self.apiKey = defaults.string(forKey: Keys.apiKey) ?? ""
        self.model = defaults.string(forKey: Keys.model) ?? savedProvider.defaultModel
        self.ollamaURL = defaults.string(forKey: Keys.ollamaURL) ?? "http://localhost:11434"
        self.continuousListening = defaults.object(forKey: Keys.continuousListening) as? Bool ?? true
        // One-time bump so users immediately get more comfortable talking & stopping thresholds
        let version = defaults.integer(forKey: Keys.defaultsVersion)
        if version < 2 {
            defaults.set(0.28, forKey: Keys.voiceThreshold)
            defaults.set(2.2, forKey: Keys.silenceTimeout)
            defaults.set(2, forKey: Keys.defaultsVersion)
        }
        let savedThreshold = defaults.double(forKey: Keys.voiceThreshold)
        self.voiceThreshold = savedThreshold > 0 ? savedThreshold : 0.28
        let savedSilence = defaults.double(forKey: Keys.silenceTimeout)
        self.silenceTimeout = savedSilence > 0 ? savedSilence : 2.2
        self.speakReplies = defaults.object(forKey: Keys.speakReplies) as? Bool ?? true
        self.geminiTTSVoice = defaults.string(forKey: Keys.geminiTTSVoice) ?? "Sulafat"
        self.defaultBrowser = defaults.string(forKey: Keys.defaultBrowser) ?? "Google Chrome"
        self.preferLLM = defaults.object(forKey: Keys.preferLLM) as? Bool ?? true
        self.confirmActions = defaults.object(forKey: Keys.confirmActions) as? Bool ?? false
    }
}
