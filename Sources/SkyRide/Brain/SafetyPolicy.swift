import Foundation

/// Central safety policy applied to EVERY action plan (both local and AI-generated).
/// Treats all AI output as untrusted until validated against this policy.
enum SafetyPolicy {
    enum Decision {
        case allow
        case confirm(reason: String)
        case block(reason: String)
    }

    static func evaluate(_ actions: [SkyAction]) -> Decision {
        for action in actions {
            switch evaluateSingle(action) {
            case .block(let reason):
                return .block(reason: reason)
            case .confirm(let reason):
                return .confirm(reason: reason)
            case .allow:
                continue
            }
        }
        return .allow
    }

    private static func evaluateSingle(_ action: SkyAction) -> Decision {
        switch action {
        case .shellCommand(let command):
            let lower = command.lowercased()
            let hardBlocked = [
                "rm -rf /", "rm -fr /", "rm -rf ~", "rm -rf /*",
                "mkfs", "dd if=", "diskutil erase", "diskutil partition",
                ":(){:|:&};:", "curl .*\\|.*sh", "wget .*\\|.*sh"
            ]
            for pattern in hardBlocked {
                if lower.range(of: pattern, options: .regularExpression) != nil {
                    return .block(reason: "Blocked destructive command for safety.")
                }
            }
            let needsConfirm = ["sudo ", "rm ", "chmod -r", "chown -r", "shutdown", "reboot", "osascript -e 'tell app \"finder\" to empty", "trash"]
            if needsConfirm.contains(where: { lower.contains($0) }) {
                return .confirm(reason: "Confirm running system command?")
            }
            return .allow

        case .closeApp(let name):
            // Safe stateless system apps can close immediately without stalling for confirmation
            let lower = name.lowercased()
            let safeToCloseImmediately = [
                "system settings", "calculator", "weather", "clock", "stocks",
                "app store", "activity monitor", "music", "photos", "maps", "calendar", "reminders"
            ]
            if safeToCloseImmediately.contains(where: { lower.contains($0) }) {
                return .allow
            }
            // Editors/browsers may hold unsaved work -> ask before quitting
            return .confirm(reason: "Quit \(name)?")

        case .systemControl(let command, _):
            switch command {
            case .quitFrontApp:
                return .confirm(reason: "Quit the current app?")
            case .lockScreen:
                return .allow
            default:
                return .allow
            }

        default:
            return .allow
        }
    }
}
