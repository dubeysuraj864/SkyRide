import Foundation

/// Ported directly from dubeysuraj864/Freya (Sources/Freya/GeminiTTS.swift).
/// Uses Google Gemini native TTS with the expressive female "Sulafat" voice,
/// automatic model rotation for free-tier quota, raw PCM->WAV wrapping, and disk caching.
struct GeminiTTSService {
    let apiKey: String
    let baseURL: String

    static let allModels = [
        "gemini-3.8-flash-lite-tts",
        "gemini-3.1-flash-tts-preview",
        "gemini-3.8-flash-tts",
        "gemini-2.5-flash-preview-tts",
        "gemini-2.5-pro-preview-tts"
    ]

    static let femaleVoices = ["Sulafat", "Aoede", "Kore", "Leda", "Zephyr"]

    init(apiKey: String, baseURL: String = "https://generativelanguage.googleapis.com/v1beta") {
        self.apiKey = apiKey
        self.baseURL = baseURL
    }

    func synthesize(text: String, voice: String = "Sulafat") async throws -> (wav: Data, model: String) {
        if let cached = SkyTTSCache.load(text: text, voice: voice) {
            return (cached, "cached")
        }

        var errors: [String] = []
        for model in Self.allModels where !SkyTTSQuota.isCoolingDown(model) {
            do {
                let wav = try await synthesizeOnce(text: text, model: model, voice: voice)
                SkyTTSCache.save(wav, text: text, voice: voice)
                return (wav, model)
            } catch let e as SkyTTSHTTPError {
                SkyTTSQuota.record(model: model, error: e)
                errors.append("\(model): \(e.localizedDescription)")
            } catch {
                errors.append("\(model): \(error.localizedDescription)")
            }
        }

        throw NSError(
            domain: "SkyRide.GeminiTTS",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: errors.isEmpty ? "Gemini TTS quota cooling down." : errors.joined(separator: " | ")]
        )
    }

    private func synthesizeOnce(text: String, model: String, voice: String) async throws -> Data {
        let payload: [String: Any] = [
            "contents": [["parts": [["text": text]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": [
                    "voiceConfig": [
                        "prebuiltVoiceConfig": ["voiceName": voice]
                    ]
                ]
            ]
        ]

        guard let url = URL(string: "\(baseURL)/models/\(model):generateContent") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard (200...299).contains(status) else {
            var msg = "HTTP \(status)"
            var retry: TimeInterval?
            var daily = false
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = json["error"] as? [String: Any],
               let m = err["message"] as? String {
                msg += " \(m.prefix(120))"
                daily = m.contains("per day")
                for d in (err["details"] as? [[String: Any]]) ?? [] {
                    if let r = d["retryDelay"] as? String,
                       let v = Double(r.trimmingCharacters(in: CharacterSet(charactersIn: "s"))) {
                        retry = v
                    }
                }
            }
            throw SkyTTSHTTPError(status: status, message: msg, retryAfter: retry, daily: daily)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let inline = parts.compactMap({ $0["inlineData"] as? [String: Any] }).first,
              let b64 = inline["data"] as? String,
              let audio = Data(base64Encoded: b64), !audio.isEmpty else {
            throw NSError(domain: "SkyRide.GeminiTTS", code: 2, userInfo: [NSLocalizedDescriptionKey: "No audio in TTS response"])
        }

        // Return WAV directly if already RIFF
        if audio.prefix(4) == Data("RIFF".utf8) {
            return audio
        }

        // Raw 16-bit little-endian PCM (audio/L16;rate=24000) -> wrap in WAV header
        let mime = (inline["mimeType"] as? String ?? "").lowercased()
        var sampleRate = 24000
        if let r = mime.range(of: "rate=") {
            let digits = mime[r.upperBound...].prefix { $0.isNumber }
            sampleRate = Int(digits) ?? 24000
        }
        return Self.wrapPCMAsWAV(pcm: audio, sampleRate: sampleRate, channels: 1, bitsPerSample: 16)
    }

    private static func wrapPCMAsWAV(pcm: Data, sampleRate: Int, channels: Int, bitsPerSample: Int) -> Data {
        let byteRate = sampleRate * channels * (bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = pcm.count
        let chunkSize = 36 + dataSize

        var header = Data()
        header.append(contentsOf: "RIFF".utf8)
        header.append(UInt32(chunkSize).littleEndianBytes)
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        header.append(UInt32(16).littleEndianBytes)          // Subchunk1Size (PCM)
        header.append(UInt16(1).littleEndianBytes)           // AudioFormat (PCM = 1)
        header.append(UInt16(channels).littleEndianBytes)
        header.append(UInt32(sampleRate).littleEndianBytes)
        header.append(UInt32(byteRate).littleEndianBytes)
        header.append(UInt16(blockAlign).littleEndianBytes)
        header.append(UInt16(bitsPerSample).littleEndianBytes)
        header.append(contentsOf: "data".utf8)
        header.append(UInt32(dataSize).littleEndianBytes)
        header.append(pcm)
        return header
    }
}

private extension FixedWidthInteger {
    var littleEndianBytes: Data {
        var val = self.littleEndian
        return Data(bytes: &val, count: MemoryLayout<Self>.size)
    }
}

struct SkyTTSHTTPError: LocalizedError {
    let status: Int
    let message: String
    let retryAfter: TimeInterval?
    let daily: Bool
    var errorDescription: String? { message }
}

enum SkyTTSQuota {
    private static let key = "skyride.tts.cooldowns"
    private static var map: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func isCoolingDown(_ model: String) -> Bool {
        (map[model] ?? 0) > Date().timeIntervalSince1970
    }

    static func record(model: String, error e: SkyTTSHTTPError) {
        let wait: TimeInterval
        switch e.status {
        case 429: wait = e.retryAfter ?? (e.daily ? 6 * 3600 : 60)
        case 404, 403: wait = 24 * 3600
        case 500...599: wait = 20
        default: return
        }
        var m = map
        m[model] = Date().timeIntervalSince1970 + max(10, wait)
        map = m
    }
}

enum SkyTTSCache {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SkyRide/tts", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func url(_ text: String, _ voice: String) -> URL {
        let norm = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var h: UInt64 = 0xcbf29ce484222325
        for b in "\(voice)|\(norm)".utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return dir.appendingPathComponent(String(h, radix: 16) + ".wav")
    }

    static func load(text: String, voice: String) -> Data? {
        let u = url(text, voice)
        guard let d = try? Data(contentsOf: u), d.count > 44 else { return nil }
        return d
    }

    static func save(_ wav: Data, text: String, voice: String) {
        try? wav.write(to: url(text, voice))
    }
}
