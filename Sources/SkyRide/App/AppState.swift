import Combine
import Foundation

@MainActor
final class AppState: ObservableObject {
    @Published var phase: SkyPhase = .idle
    @Published var displayTranscript: String = ""
    @Published var statusText: String = "Listening…"
    @Published var typedCommand: String = ""
    @Published var isPillExpanded: Bool = false
    @Published var showTypeBar: Bool = false
    @Published var showSettings: Bool = false
    @Published var isAlwaysListening: Bool = false

    let settings = SkySettings.shared
    let voiceEngine = VoiceEngine()
    let speechOutput = SpeechOutput()

    private let automationEngine = AutomationEngine()
    private var cancellables = Set<AnyCancellable>()
    private var pillDismissWorkItem: DispatchWorkItem?
    private var pendingConfirmation: ActionPlan?
    private var lastHandledCommand: String = ""
    private var lastHandledAt: Date = .distantPast
    private var activeTask: Task<Void, Never>?

    init() {
        wireCallbacks()

        // Update live caption pill while user speaks
        voiceEngine.$transcript
            .receive(on: DispatchQueue.main)
            .sink { [weak self] text in
                guard let self, !text.isEmpty else { return }
                self.displayTranscript = text
                self.statusText = "Listening…"
                self.phase = .speakingIn
                self.expandPill(autoHideAfter: nil)
            }
            .store(in: &cancellables)

        voiceEngine.$permissionError
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                guard let self else { return }
                self.phase = .error
                self.statusText = message
                self.expandPill(autoHideAfter: 4.5)
            }
            .store(in: &cancellables)

        // Pause voice capture while Sky is speaking aloud to prevent echo loops
        speechOutput.$isSpeaking
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] speaking in
                guard let self else { return }
                if speaking {
                    self.voiceEngine.pauseForSpeechOutput()
                } else {
                    self.voiceEngine.resumeAfterSpeechOutput()
                }
            }
            .store(in: &cancellables)
    }

    func startIfEnabled() {
        if settings.continuousListening {
            activateContinuousListening()
        }
    }

    func toggleContinuousListening() {
        if isAlwaysListening {
            pauseContinuousListening()
        } else {
            activateContinuousListening()
        }
    }

    func setContinuousMode(_ enabled: Bool) {
        if enabled {
            activateContinuousListening()
        } else {
            pauseContinuousListening()
        }
    }

    func activateContinuousListening() {
        settings.continuousListening = true
        isAlwaysListening = true
        showTypeBar = false
        phase = .listening
        displayTranscript = ""
        statusText = "Listening continuously…"
        expandPill(autoHideAfter: 1.8)
        voiceEngine.startContinuousListening()
    }

    func pauseContinuousListening() {
        settings.continuousListening = false
        isAlwaysListening = false
        speechOutput.stop()
        voiceEngine.stopListening()
        phase = .idle
        displayTranscript = ""
        statusText = "Paused"
        expandPill(autoHideAfter: 1.2)
    }

    func openTypeBar() {
        showTypeBar = true
        isPillExpanded = true
        pillDismissWorkItem?.cancel()
    }

    func closeTypeBar() {
        showTypeBar = false
        isPillExpanded = false
    }

    func submitTypedCommand() {
        let text = typedCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        typedCommand = ""
        showTypeBar = false
        Task {
            await handleCommand(text)
        }
    }

    func handleCommand(_ text: String) async {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Immediate cancel / stop support
        if lower == "cancel" || lower == "never mind" || lower == "abort" || (lower == "stop" && (speechOutput.isSpeaking || pendingConfirmation != nil)) {
            speechOutput.stop()
            activeTask?.cancel()
            pendingConfirmation = nil
            phase = isAlwaysListening ? .listening : .idle
            displayTranscript = ""
            statusText = "Cancelled"
            expandPill(autoHideAfter: 1.5)
            return
        }

        // Resolve pending safety confirmation by voice ("yes"/"confirm"/"go ahead" or "no")
        if let pending = pendingConfirmation {
            if ["yes", "yeah", "yep", "confirm", "go ahead", "do it", "sure"].contains(lower) {
                pendingConfirmation = nil
                await executePlan(pending, bypassSafetyConfirm: true)
                return
            } else if ["no", "nope", "don't", "do not"].contains(lower) {
                pendingConfirmation = nil
                phase = isAlwaysListening ? .listening : .idle
                statusText = "Cancelled"
                expandPill(autoHideAfter: 1.6)
                return
            }
            // User gave a brand-new command -> discard old confirmation
            pendingConfirmation = nil
        }

        // Idempotency guard: prevent duplicate speech callbacks executing the same command twice within 1.5s
        let now = Date()
        if lower == lastHandledCommand && now.timeIntervalSince(lastHandledAt) < 1.5 {
            return
        }
        lastHandledCommand = lower
        lastHandledAt = now

        speechOutput.stop()
        displayTranscript = text
        phase = .thinking
        statusText = "Thinking…"
        expandPill(autoHideAfter: nil)

        let plan = await ActionPlanner.plan(text, settings: settings)
        await executePlan(plan, bypassSafetyConfirm: false)
    }

    private func executePlan(_ plan: ActionPlan, bypassSafetyConfirm: Bool) async {
        guard !plan.actions.isEmpty else {
            if plan.reply.isEmpty {
                // Silent ignore (filler / casual chatter) — keep the orb pure and calm
                isPillExpanded = false
                phase = isAlwaysListening ? .listening : .idle
                return
            }
            phase = .done
            statusText = plan.reply
            expandPill(autoHideAfter: 2.6)
            if plan.shouldSpeakReply {
                speechOutput.speak(plan.reply, enabled: settings.speakReplies)
            }
            restoreListeningPhaseSoon()
            return
        }

        // Enforce SafetyPolicy on EVERY plan (local and AI-generated)
        if !bypassSafetyConfirm {
            switch SafetyPolicy.evaluate(plan.actions) {
            case .block(let reason):
                phase = .error
                statusText = reason
                expandPill(autoHideAfter: 3.8)
                speechOutput.speak(reason, enabled: settings.speakReplies)
                restoreListeningPhaseSoon()
                return
            case .confirm(let reason):
                if settings.confirmActions {
                    pendingConfirmation = plan
                    phase = .thinking
                    statusText = "\(reason) (say yes / no)"
                    expandPill(autoHideAfter: 8.0)
                    speechOutput.speak(reason, enabled: settings.speakReplies)
                    return
                }
                // Cross-questioning is OFF -> execute immediately!
                break
            case .allow:
                break
            }
        }

        phase = .executing
        statusText = plan.actions.first?.summary ?? "Running…"

        var failedDetail: String?
        await automationEngine.execute(plan.actions) { [weak self] index, status, detail in
            guard let self else { return }
            if status == .running, index < plan.actions.count {
                self.statusText = plan.actions[index].summary
            }
            if status == .failed {
                failedDetail = detail ?? "Action failed"
            }
        }

        if let failedDetail {
            phase = .error
            statusText = failedDetail
            expandPill(autoHideAfter: 3.8)
            speechOutput.speak("Sorry, I hit an issue.", enabled: settings.speakReplies)
        } else {
            phase = .done
            statusText = plan.reply
            expandPill(autoHideAfter: 2.0)
            if plan.shouldSpeakReply {
                speechOutput.speak(plan.reply, enabled: settings.speakReplies)
            }
        }

        restoreListeningPhaseSoon()
    }

    private func expandPill(autoHideAfter delay: TimeInterval?) {
        pillDismissWorkItem?.cancel()
        isPillExpanded = true
        guard let delay else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.showTypeBar else { return }
            self.isPillExpanded = false
        }
        pillDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func restoreListeningPhaseSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self else { return }
            if self.isAlwaysListening && !self.voiceEngine.isSpeechDetected {
                self.phase = .listening
            } else if !self.isAlwaysListening {
                self.phase = .idle
            }
        }
    }

    private func wireCallbacks() {
        voiceEngine.onSpeechStart = { [weak self] in
            guard let self, self.isAlwaysListening else { return }
            self.phase = .speakingIn
            self.statusText = "Hearing you…"
            self.expandPill(autoHideAfter: nil)
        }

        voiceEngine.onCommandFinalized = { [weak self] spoken in
            guard let self else { return }
            Task {
                await self.handleCommand(spoken)
            }
        }
    }
}
