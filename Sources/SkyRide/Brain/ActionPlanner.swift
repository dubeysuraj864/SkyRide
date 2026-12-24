import Foundation

/// Orchestrates command planning:
/// - Concrete commands execute silently (no noisy spoken reply).
/// - Ambiguous commands ask a single brief clarifying question aloud.
/// - Casual greetings / filler words stay calm and never dump help text.
@MainActor
enum ActionPlanner {
    static func plan(_ input: String, settings: SkySettings) async -> ActionPlan {
        let normalized = SpeechNormalizer.normalize(input)
        guard !normalized.isEmpty else {
            return ActionPlan(actions: [], reply: "", source: .local, shouldSpeakReply: false)
        }

        let lower = normalized.lowercased()
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))

        // Ignore filler / ambient noise words completely
        let fillers: Set<String> = ["um", "uh", "hmm", "hm", "ah", "oh", "okay", "ok", "yeah", "yep", "yes", "no", "nope", "well", "so"]
        if fillers.contains(lower) {
            return ActionPlan(actions: [], reply: "", source: .local, shouldSpeakReply: false)
        }

        // Repeat last safe non-destructive action
        if lower == "do that again" || lower == "repeat that" || lower == "do it again" {
            if let last = ContextMemory.shared.lastSafePlan {
                return ActionPlan(actions: last.actions, reply: "Repeating: \(last.reply)", source: .local, shouldSpeakReply: false)
            }
            return ActionPlan(actions: [], reply: "Nothing safe to repeat yet.", source: .local, shouldSpeakReply: true)
        }

        // Brief friendly greeting — never spam command examples
        let greetings: Set<String> = ["hello", "hi", "hey", "hey sky", "hi sky", "yo", "good morning", "good evening", "good afternoon"]
        if greetings.contains(lower) {
            return ActionPlan(actions: [], reply: "Hey, go ahead.", source: .local, shouldSpeakReply: false)
        }

        // Ambiguous single-word intents -> ask a short clarifying question aloud
        if let clarification = detectAmbiguity(lower) {
            return ActionPlan(actions: [], reply: clarification, source: .local, shouldSpeakReply: true)
        }

        if settings.preferLLM && settings.hasConfiguredLLM {
            if let llmPlan = try? await LLMPlanner.plan(normalized, settings: settings),
               !llmPlan.actions.isEmpty || !llmPlan.reply.isEmpty {
                let speakIt = llmPlan.actions.isEmpty && !llmPlan.reply.isEmpty
                ContextMemory.shared.record(actions: llmPlan.actions, plan: llmPlan)
                return ActionPlan(actions: llmPlan.actions, reply: llmPlan.reply, source: llmPlan.source, shouldSpeakReply: speakIt)
            }
        }

        // Concrete local command -> execute silently! (unless it's a quick spoken answer like time/date)
        if let localPlan = LocalPlanner.plan(normalized) {
            ContextMemory.shared.record(actions: localPlan.actions, plan: localPlan)
            return localPlan
        }

        // Fallback to LLM if configured
        if settings.hasConfiguredLLM {
            do {
                let llmPlan = try await LLMPlanner.plan(normalized, settings: settings)
                let speakIt = llmPlan.actions.isEmpty && !llmPlan.reply.isEmpty
                ContextMemory.shared.record(actions: llmPlan.actions, plan: llmPlan)
                return ActionPlan(actions: llmPlan.actions, reply: llmPlan.reply, source: llmPlan.source, shouldSpeakReply: speakIt)
            } catch {
                return ActionPlan(
                    actions: [],
                    reply: "Couldn't reach \(settings.provider.rawValue).",
                    source: .local,
                    shouldSpeakReply: true
                )
            }
        }

        // Unrecognized casual speech -> stay completely silent!
        return ActionPlan(actions: [], reply: "", source: .local, shouldSpeakReply: false)
    }

    private static func detectAmbiguity(_ lower: String) -> String? {
        switch lower {
        case "open", "launch", "start":
            return "Which app should I open?"
        case "close", "quit":
            return "Which app should I close?"
        case "search", "google", "look up":
            return "What should I search for?"
        case "split", "tile", "arrange":
            return "Which windows should I put side by side?"
        case "music":
            return "Do you want me to play, pause, or skip?"
        case "volume":
            return "Should I turn it up, down, or mute it?"
        default:
            return nil
        }
    }
}
