import AVFoundation
import Foundation

/// 3-tier natural female voice engine:
/// 1. Gemini Native TTS (voice: "Sulafat", ported from dubeysuraj864/Freya) when GEMINI_API_KEY is set.
/// 2. Microsoft Edge Neural TTS (`edge-tts`, voice: "en-US-AvaNeural") — free, human-like, no API key needed.
/// 3. Freya's ranked best macOS female voice fallback (filters out robotic eloquence voices).
@MainActor
final class SpeechOutput: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    @Published var isSpeaking = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, enabled: Bool) {
        guard enabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stop()

        let settings = SkySettings.shared
        let geminiKey = settings.effectiveGeminiKey
        let voiceName = settings.geminiTTSVoice

        // 1. Primary: Freya's Gemini Native TTS ("Sulafat" woman voice)
        if !geminiKey.isEmpty {
            isSpeaking = true
            Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    let service = GeminiTTSService(apiKey: geminiKey)
                    let (wav, _) = try await service.synthesize(text: trimmed, voice: voiceName)
                    await self?.playAudioData(wav)
                } catch {
                    let ok = await Self.tryEdgeTTS(text: trimmed)
                    if let data = ok {
                        await self?.playAudioData(data)
                    } else {
                        await self?.fallbackSystemSpeak(trimmed)
                    }
                }
            }
            return
        }

        // 2. Secondary (zero key required!): edge-tts neural woman voice (en-US-AvaNeural)
        if Self.findEdgeTTS() != nil {
            isSpeaking = true
            Task.detached(priority: .userInitiated) { [weak self] in
                if let mp3 = await Self.tryEdgeTTS(text: trimmed) {
                    await self?.playAudioData(mp3)
                } else {
                    await self?.fallbackSystemSpeak(trimmed)
                }
            }
            return
        }

        // 3. Offline fallback: best female macOS voice using Freya's exact ranking
        fallbackSystemSpeak(trimmed)
    }

    func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    private func playAudioData(_ data: Data) {
        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.volume = 0.94
            player.prepareToPlay()
            self.audioPlayer = player
            if !player.play() {
                isSpeaking = false
            }
        } catch {
            isSpeaking = false
        }
    }

    private func fallbackSystemSpeak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        utterance.pitchMultiplier = 1.02
        utterance.volume = 0.88
        utterance.voice = Self.selectBestFemaleVoice()
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    private static func tryEdgeTTS(text: String) async -> Data? {
        guard let edgePath = findEdgeTTS() else { return nil }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyride-edge-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: edgePath)
        process.arguments = [
            "--voice", "en-US-AvaNeural",
            "--text", text,
            "--write-media", tempURL.path
        ]
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return try? Data(contentsOf: tempURL)
        } catch {
            return nil
        }
    }

    private static func findEdgeTTS() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/Library/Python/3.9/bin/edge-tts",
            "\(home)/Library/Python/3.11/bin/edge-tts",
            "\(home)/Library/Python/3.12/bin/edge-tts",
            "\(home)/.local/bin/edge-tts",
            "/opt/homebrew/bin/edge-tts",
            "/usr/local/bin/edge-tts"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Exact ranking from dubeysuraj864/Freya SpeechManager.swift
    private static func selectBestFemaleVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let preferredNames = ["Zoe", "Ava", "Samantha", "Allison", "Susan", "Serena", "Kate", "Karen", "Moira", "Tessa", "Victoria", "Nicky"]

        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            var r = 0
            if v.quality == .premium { r += 200 }
            else if v.quality == .enhanced { r += 100 }
            if let i = preferredNames.firstIndex(where: { v.name.localizedCaseInsensitiveContains($0) }) {
                r += 50 - i
            }
            if v.language == "en-US" { r += 5 }
            if v.identifier.contains("eloquence") || v.identifier.contains("speech.synthesis.voice") {
                r -= 80
            }
            return r
        }

        return voices.max(by: { rank($0) < rank($1) }) ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}

extension SpeechOutput: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.audioPlayer = nil
            self.isSpeaking = false
        }
    }
}
