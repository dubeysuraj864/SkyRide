import ApplicationServices
import Foundation

enum AppleScriptError: LocalizedError {
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .executionFailed(let message):
            return message
        }
    }
}

/// Executes AppleScript via `/usr/bin/osascript` for maximum stability across threads
/// and clean stdout/stderr error reporting.
enum AppleScriptRunner {
    @discardableResult
    static func run(_ script: String, timeout: TimeInterval = 10) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            throw AppleScriptError.executionFailed("That took too long — please try again.")
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let errorText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if process.terminationStatus != 0 {
            throw AppleScriptError.executionFailed(friendlyError(errorText))
        }
        return output
    }

    /// Converts raw AppleScript / System Events errors into accurate, plain-English messages.
    /// When Accessibility truly isn't granted, triggers the real macOS prompt directly.
    static func friendlyError(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("not allowed to send keystrokes") || lower.contains("assistive access") || lower.contains("-25211") {
            let trusted = AXIsProcessTrusted()
            if !trusted {
                DispatchQueue.main.async {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                }
                return "Please allow Accessibility for SkyRide."
            }
            return "Toggle SkyRide off & on in Accessibility (new build)."
        }
        if lower.contains("not authorized to send apple events") || lower.contains("-1743") {
            return "Please allow Automation for SkyRide in Settings."
        }
        if lower.contains("user canceled") || lower.contains("(-128)") {
            return "Canceled."
        }
        if lower.contains("timed out") {
            return "That took too long — please try again."
        }
        if lower.contains("can’t get application") || lower.contains("can't get application") || lower.contains("application isn’t running") || lower.contains("application isn't running") {
            return "That app isn't open right now."
        }
        if lower.contains("can’t get process") || lower.contains("can't get process") || lower.contains("can’t get window") || lower.contains("can't get window") || lower.contains("invalid index") || lower.contains("-1728") {
            return "Couldn't find that window."
        }
        return "Sorry, I couldn't do that."
    }

    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}
