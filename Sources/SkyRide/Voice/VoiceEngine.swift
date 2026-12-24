import AVFoundation
import Foundation
import Speech

/// Continuous hands-free voice engine with adaptive RMS threshold & silence endpointing.
/// Stays armed continuously, filters ambient noise below the configured threshold,
/// captures every command automatically, and re-arms smoothly after execution.
@MainActor
final class VoiceEngine: ObservableObject {
    @Published var isListening: Bool = false
    @Published var isSpeechDetected: Bool = false
    @Published var transcript: String = ""
    @Published var audioLevel: Float = 0.0
    @Published var ambientFloor: Float = 0.06
    @Published var permissionError: String?

    /// Fired as soon as user starts speaking above threshold.
    var onSpeechStart: (() -> Void)?
    /// Fired when user finishes speaking and a non-empty command is ready.
    var onCommandFinalized: ((String) -> Void)?

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var silenceTimer: Timer?
    private var restartWorkItem: DispatchWorkItem?
    private var shouldStayArmed = false
    private var isPausedForSpeechOutput = false

    private var latestPartialText = ""
    private var lastSpeechAboveThreshold: Date = .distantPast
    private var consecutiveAboveFrames = 0
    private var sessionStartTime: Date = .distantPast
    private var ignoreResultsUntil: Date = .distantPast

    func requestPermissions() async -> Bool {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        let micGranted = await AVCaptureDevice.requestAccess(for: .audio)

        if speechStatus != .authorized {
            permissionError = "Enable Speech Recognition in System Settings."
            return false
        }
        if !micGranted {
            permissionError = "Enable Microphone in System Settings."
            return false
        }
        permissionError = nil
        return true
    }

    func startContinuousListening() {
        shouldStayArmed = true
        isPausedForSpeechOutput = false
        Task {
            let ok = await requestPermissions()
            guard ok else { return }
            self.beginRecognitionSession()
        }
    }

    func stopListening() {
        shouldStayArmed = false
        isPausedForSpeechOutput = false
        teardownSession()
        isListening = false
        isSpeechDetected = false
        audioLevel = 0
        transcript = ""
    }

    /// Temporarily mutes recognition so Sky never hears its own spoken replies.
    func pauseForSpeechOutput() {
        guard shouldStayArmed else { return }
        isPausedForSpeechOutput = true
        ignoreResultsUntil = Date().addingTimeInterval(30)
        silenceTimer?.invalidate()
        silenceTimer = nil
        isSpeechDetected = false
        latestPartialText = ""
    }

    func resumeAfterSpeechOutput() {
        guard shouldStayArmed else { return }
        isPausedForSpeechOutput = false
        ignoreResultsUntil = Date().addingTimeInterval(0.35)
        latestPartialText = ""
        transcript = ""
        isSpeechDetected = false
        if !isListening {
            scheduleRestart(after: 0.25)
        }
    }

    private func teardownSession() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil

        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func beginRecognitionSession() {
        teardownSession()

        guard shouldStayArmed else { return }
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            permissionError = "Speech recognizer unavailable."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(macOS 13.0, *) {
            request.addsPunctuation = false
        }

        recognitionRequest = request
        latestPartialText = ""
        sessionStartTime = Date()
        isListening = true
        isSpeechDetected = false

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            let level = Self.computeNormalizedLevel(from: buffer)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.isPausedForSpeechOutput {
                    self.recognitionRequest?.append(buffer)
                }
                self.processAudioLevel(level)
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            permissionError = "Microphone error: \(error.localizedDescription)"
            isListening = false
            return
        }

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.handleTranscription(text, isFinal: result.isFinal)
                }
                if error != nil {
                    if self.shouldStayArmed {
                        self.teardownSession()
                        self.isListening = false
                        self.scheduleRestart(after: 0.45)
                    }
                }
            }
        }
    }

    private func processAudioLevel(_ raw: Float) {
        // Silky exponential attack/release damping so the orb never jitters or flickers
        let smoothing: Float = raw > audioLevel ? 0.24 : 0.09
        audioLevel = audioLevel + (raw - audioLevel) * smoothing

        guard !isPausedForSpeechOutput, Date() >= ignoreResultsUntil else { return }

        // Slowly adapt ambient noise floor when speech isn't active
        if !isSpeechDetected {
            ambientFloor = ambientFloor * 0.96 + raw * 0.04
        }

        // Effective threshold = max(user slider, ambient floor + safety margin)
        let userThreshold = Float(SkySettings.shared.voiceThreshold)
        let effectiveThreshold = max(userThreshold, min(ambientFloor + 0.07, 0.55))

        if audioLevel >= effectiveThreshold {
            consecutiveAboveFrames += 1
            // Require sustained speech (2 frames) so brief bumps/clicks don't false-trigger
            if consecutiveAboveFrames >= 2 {
                lastSpeechAboveThreshold = Date()
                if !isSpeechDetected {
                    isSpeechDetected = true
                    onSpeechStart?()
                }
            }
        } else {
            consecutiveAboveFrames = 0
            if isSpeechDetected {
                let elapsed = Date().timeIntervalSince(lastSpeechAboveThreshold)
                let timeout = SkySettings.shared.silenceTimeout
                if elapsed >= timeout && latestPartialText.isEmpty {
                    // Noise burst with no actual speech words -> return to armed idle silently
                    isSpeechDetected = false
                }
            }
        }
    }

    private func handleTranscription(_ rawText: String, isFinal: Bool) {
        guard !isPausedForSpeechOutput, Date() >= ignoreResultsUntil else { return }

        let cleaned = stripWakeWord(from: rawText)
        guard !cleaned.isEmpty else { return }

        // Only accept transcripts if energy crossed threshold recently (filters distant TV/noise)
        let recentlySpoke = Date().timeIntervalSince(lastSpeechAboveThreshold) < 2.2
        if !isSpeechDetected && !recentlySpoke {
            // Ignore faint background chatter below threshold
            return
        }

        if !isSpeechDetected {
            isSpeechDetected = true
            onSpeechStart?()
        }

        latestPartialText = cleaned
        transcript = cleaned

        silenceTimer?.invalidate()

        if isFinal {
            finalizeCommandAndRearm()
        } else {
            let timeout = SkySettings.shared.silenceTimeout
            silenceTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.finalizeCommandAndRearm()
                }
            }
        }
    }

    private func finalizeCommandAndRearm() {
        silenceTimer?.invalidate()
        silenceTimer = nil

        let command = latestPartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        latestPartialText = ""
        transcript = ""
        isSpeechDetected = false

        // Rotate the recognition session cleanly so old words don't accumulate
        teardownSession()
        isListening = false

        if !command.isEmpty {
            onCommandFinalized?(command)
        }

        if shouldStayArmed {
            // Keep listening forever with a short breath between commands
            scheduleRestart(after: command.isEmpty ? 0.30 : 0.45)
        }
    }

    private func scheduleRestart(after delay: TimeInterval) {
        restartWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.shouldStayArmed, !self.isListening else { return }
            self.beginRecognitionSession()
        }
        restartWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func stripWakeWord(from text: String) -> String {
        let lower = text.lowercased()
        let prefixes = ["hey sky,", "hey sky", "hi sky,", "hi sky", "ok sky,", "ok sky", "okay sky,", "okay sky", "sky,"]
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let start = text.index(text.startIndex, offsetBy: prefix.count)
                return text[start...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func computeNormalizedLevel(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }

        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        let db = 20 * log10(max(rms, 0.0001))
        let normalized = (db + 52) / 42
        return min(max(normalized, 0), 1)
    }
}
