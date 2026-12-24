import Foundation

/// Optional LLM-powered planner supporting Gemini, OpenAI, and local Ollama.
/// Converts arbitrary natural language requests into structured SkyAction JSON.
enum LLMPlanner {
    private static let systemPrompt = """
    You are Sky, a concise macOS voice assistant inside SkyRide.
    Convert the user's request into a JSON object with this EXACT shape:
    {
      "reply": "Short friendly confirmation (max 15 words)",
      "actions": [
        { "type": "...", ... }
      ]
    }
    Supported action objects:
    - { "type": "openApp", "name": "Google Chrome" }
    - { "type": "closeApp", "name": "Safari" }
    - { "type": "openURL", "url": "https://example.com", "browser": "Google Chrome" }
    - { "type": "searchWeb", "query": "swiftui", "engine": "google|youtube|github", "browser": "Google Chrome" }
    - { "type": "openSettingsPane", "pane": "wifi|bluetooth|sound|display|battery|privacy|accessibility|general" }
    - { "type": "browserTab", "command": "newTab|closeTab|nextTab|previousTab|newWindow|duplicateTab|reopenTab", "browser": "Google Chrome" }
    - { "type": "browserNavigate", "command": "back|forward|reload|focusAddressBar|zoomIn|zoomOut|zoomReset", "browser": "Google Chrome" }
    - { "type": "browserScroll", "direction": "down|up|top|bottom", "amount": 520, "browser": "Google Chrome" }
    - { "type": "browserClick", "target": "Sign In", "browser": "Google Chrome" }
    - { "type": "browserType", "text": "hello", "submit": true, "browser": "Google Chrome" }
    - { "type": "browserFind", "query": "pricing", "browser": "Google Chrome" }
    - { "type": "closeWindowMatching", "query": "youtube", "browser": "Google Chrome" }
    - { "type": "closeTabMatching", "query": "github", "browser": "Google Chrome" }
    - { "type": "focusTabMatching", "query": "gmail", "browser": "Google Chrome" }
    - { "type": "openResult", "index": 1, "browser": "Google Chrome" }
    - { "type": "tileWindow", "appName": "Google Chrome", "position": "leftHalf|rightHalf|topHalf|bottomHalf|topLeft|topRight|bottomLeft|bottomRight|full|center", "windowIndex": 1 }
    - { "type": "splitBrowserWindows", "browser": "Google Chrome", "leftURL": null, "rightURL": null }
    - { "type": "splitApps", "leftApp": "Google Chrome", "rightApp": "Visual Studio Code" }
    - { "type": "moveWindowToDisplay", "appName": "Google Chrome", "target": "external|primary|other", "position": "center|full|leftHalf|rightHalf" }
    - { "type": "mediaControl", "command": "play|pause|toggle|next|previous|searchAndPlay", "query": "lo-fi" }
    - { "type": "systemControl", "command": "volumeUp|volumeDown|setVolume|mute|unmute|darkModeToggle|darkModeOn|darkModeOff|screenshot|screenshotSelection|lockScreen|sleepDisplay|showDesktop|missionControl|minimizeWindow", "value": 50 }
    - { "type": "keyShortcut", "keys": "cmd+shift+p" }
    - { "type": "typeText", "text": "Hello" }
    - { "type": "speak", "text": "Short answer" }

    For multi-step requests ("open Chrome, then search YouTube for X, then open Slack"), emit ALL actions in exact order inside "actions".
    If the user says "close system settings" use closeApp, NOT openSettingsPane.
    If the user says "open YouTube and search X", emit searchWeb with engine="youtube".
    Return ONLY valid JSON with no markdown code fences.
    """

    @MainActor
    static func plan(_ input: String, settings: SkySettings) async throws -> ActionPlan {
        let provider = settings.provider
        let contextSnapshot = ContextMemory.shared.snapshotForLLM()
        let contextualPrompt = """
        Live macOS context:
        \(contextSnapshot)

        User request: \(input)
        """
        let rawJSON: String

        switch provider {
        case .none:
            throw NSError(domain: "SkyRide", code: 1, userInfo: [NSLocalizedDescriptionKey: "No LLM provider configured."])
        case .gemini:
            rawJSON = try await callGeminiWithFallback(
                input: contextualPrompt,
                apiKey: settings.effectiveAPIKey,
                preferredModel: settings.model.isEmpty ? provider.defaultModel : settings.model
            )
        case .openai:
            rawJSON = try await callOpenAI(input: contextualPrompt, apiKey: settings.effectiveAPIKey, model: settings.model.isEmpty ? provider.defaultModel : settings.model)
        case .ollama:
            rawJSON = try await callOllama(input: contextualPrompt, baseURL: settings.ollamaURL, model: settings.model.isEmpty ? provider.defaultModel : settings.model)
        }

        let cleaned = extractJSONObject(from: rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "SkyRide", code: 2, userInfo: [NSLocalizedDescriptionKey: "LLM returned invalid JSON."])
        }

        let reply = (dict["reply"] as? String) ?? "Done."
        let actionDicts = (dict["actions"] as? [[String: Any]]) ?? []
        let actions = actionDicts.compactMap(decodeAction)

        let source: PlanSource
        switch provider {
        case .gemini: source = .gemini
        case .openai: source = .openai
        case .ollama: source = .ollama
        case .none: source = .local
        }

        return ActionPlan(actions: actions, reply: reply, source: source)
    }

    // MARK: - Provider calls

    /// Rotates across Freya's proven Gemini model chain so a single rate-limit never fails a command.
    private static func callGeminiWithFallback(input: String, apiKey: String, preferredModel: String) async throws -> String {
        let chain = [preferredModel, "gemini-3-flash-preview", "gemini-3.1-flash-lite-preview", "gemini-3.5-flash-lite"]
        var uniqueModels: [String] = []
        for m in chain where !m.isEmpty && !uniqueModels.contains(m) {
            uniqueModels.append(m)
        }
        var lastError: Error?
        for model in uniqueModels {
            do {
                return try await callGemini(input: input, apiKey: apiKey, model: model)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "SkyRide", code: 3, userInfo: [NSLocalizedDescriptionKey: "All Gemini models failed."])
    }

    private static func callGemini(input: String, apiKey: String, model: String) async throws -> String {
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-goog-api-key")
        request.timeoutInterval = 20

        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": [["parts": [["text": input]]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.1]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw NSError(domain: "SkyRide", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unexpected Gemini response."])
        }
        return text
    }

    private static func callOpenAI(input: String, apiKey: String, model: String) async throws -> String {
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        let body: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": input]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "SkyRide", code: 4, userInfo: [NSLocalizedDescriptionKey: "Unexpected OpenAI response."])
        }
        return content
    }

    private static func callOllama(input: String, baseURL: String, model: String) async throws -> String {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/api/chat") else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "format": "json",
            "keep_alive": "30m",
            "options": [
                "temperature": 0.0,
                "num_predict": 320
            ],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": input]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "SkyRide", code: 5, userInfo: [NSLocalizedDescriptionKey: "Unexpected Ollama response."])
        }
        return content
    }

    // MARK: - JSON Decoding

    private static func extractJSONObject(from raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = stripped.firstIndex(of: "{"),
              let end = stripped.lastIndex(of: "}") else {
            return stripped
        }
        return String(stripped[start...end])
    }

    private static func decodeAction(_ d: [String: Any]) -> SkyAction? {
        guard let type = d["type"] as? String else { return nil }
        switch type {
        case "openApp":
            guard let name = d["name"] as? String else { return nil }
            return .openApp(name: name)
        case "closeApp":
            guard let name = d["name"] as? String else { return nil }
            return .closeApp(name: name)
        case "openURL":
            guard let url = d["url"] as? String else { return nil }
            return .openURL(url: url, browser: d["browser"] as? String)
        case "searchWeb":
            guard let query = d["query"] as? String else { return nil }
            return .searchWeb(query: query, engine: (d["engine"] as? String) ?? "google", browser: d["browser"] as? String)
        case "openSettingsPane":
            return .openSettingsPane(pane: d["pane"] as? String)
        case "browserTab":
            guard let cmdStr = d["command"] as? String else { return nil }
            let map: [String: BrowserTabCommand] = [
                "newTab": .newTab, "closeTab": .closeTab, "nextTab": .nextTab,
                "previousTab": .previousTab, "newWindow": .newWindow,
                "duplicateTab": .duplicateTab, "reopenTab": .reopenTab
            ]
            guard let cmd = map[cmdStr] else { return nil }
            return .browserTab(command: cmd, browser: d["browser"] as? String)
        case "browserNavigate":
            guard let cmdStr = d["command"] as? String,
                  let cmd = BrowserNavCommand(rawValue: cmdStr) else { return nil }
            return .browserNavigate(command: cmd, browser: d["browser"] as? String)
        case "browserScroll":
            let dir = (d["direction"] as? String).flatMap(ScrollDirection.init(rawValue:)) ?? .down
            let amount = (d["amount"] as? Int) ?? 520
            return .browserScroll(direction: dir, amount: amount, browser: d["browser"] as? String)
        case "browserClick":
            guard let target = d["target"] as? String else { return nil }
            return .browserClick(target: target, browser: d["browser"] as? String)
        case "browserType":
            guard let text = d["text"] as? String else { return nil }
            return .browserType(text: text, submit: (d["submit"] as? Bool) ?? false, browser: d["browser"] as? String)
        case "browserFind":
            guard let query = d["query"] as? String else { return nil }
            return .browserFind(query: query, browser: d["browser"] as? String)
        case "closeWindowMatching":
            guard let query = d["query"] as? String else { return nil }
            return .closeWindowMatching(query: query, browser: d["browser"] as? String)
        case "closeTabMatching":
            guard let query = d["query"] as? String else { return nil }
            return .closeTabMatching(query: query, browser: d["browser"] as? String)
        case "focusTabMatching":
            guard let query = d["query"] as? String else { return nil }
            return .focusTabMatching(query: query, browser: d["browser"] as? String)
        case "openResult":
            let idx = (d["index"] as? Int) ?? 1
            return .openResult(index: idx, browser: d["browser"] as? String)
        case "tileWindow":
            let pos = (d["position"] as? String).flatMap(WindowPosition.init(rawValue:)) ?? .leftHalf
            return .tileWindow(appName: d["appName"] as? String, position: pos, windowIndex: d["windowIndex"] as? Int)
        case "splitBrowserWindows":
            return .splitBrowserWindows(browser: d["browser"] as? String, leftURL: d["leftURL"] as? String, rightURL: d["rightURL"] as? String)
        case "splitApps":
            guard let left = d["leftApp"] as? String, let right = d["rightApp"] as? String else { return nil }
            return .splitApps(leftApp: left, rightApp: right)
        case "moveWindowToDisplay":
            let target = (d["target"] as? String).flatMap(DisplayTarget.init(rawValue:)) ?? .external
            let pos = (d["position"] as? String).flatMap(WindowPosition.init(rawValue:))
            return .moveWindowToDisplay(appName: d["appName"] as? String, target: target, position: pos)
        case "mediaControl":
            let cmd = (d["command"] as? String).flatMap(MediaCommand.init(rawValue:)) ?? .play
            return .mediaControl(command: cmd, query: d["query"] as? String)
        case "systemControl":
            guard let cmdStr = d["command"] as? String,
                  let cmd = SystemCommand(rawValue: cmdStr) else { return nil }
            return .systemControl(command: cmd, value: d["value"] as? Int)
        case "keyShortcut":
            guard let keys = d["keys"] as? String else { return nil }
            return .keyShortcut(keys: keys)
        case "typeText":
            guard let text = d["text"] as? String else { return nil }
            return .typeText(text: text)
        case "speak":
            guard let text = d["text"] as? String else { return nil }
            return .speak(text: text)
        default:
            return nil
        }
    }
}
