import AppKit
import Foundation

/// Lightweight memory of the most recent app, browser, and frontmost window
/// so pronouns like "it", "close it", "put it on the left", "refresh it" resolve accurately.
@MainActor
final class ContextMemory {
    static let shared = ContextMemory()

    var lastApp: String?
    var lastBrowser: String = "Google Chrome"
    var lastCommandSummary: String?
    var lastSafePlan: ActionPlan?
    var lastQuery: String?

    private init() {}

    func record(actions: [SkyAction], plan: ActionPlan? = nil) {
        if let plan, !actions.isEmpty, case .allow = SafetyPolicy.evaluate(actions) {
            lastSafePlan = plan
        }
        for action in actions {
            switch action {
            case .searchWeb(let query, _, let browser):
                lastQuery = query
                if let browser, !browser.isEmpty {
                    lastBrowser = browser
                    lastApp = browser
                }
            case .openApp(let name), .closeApp(let name):
                lastApp = name
                if isBrowserName(name) {
                    lastBrowser = name
                }
            case .openURL(_, let browser),
                 .browserTab(_, let browser),
                 .browserNavigate(_, let browser),
                 .browserScroll(_, _, let browser),
                 .browserClick(_, let browser),
                 .browserType(_, _, let browser),
                 .browserFind(_, let browser):
                if let browser, !browser.isEmpty {
                    lastBrowser = browser
                    lastApp = browser
                }
            case .tileWindow(let appName, _, _):
                if let appName, !appName.isEmpty {
                    lastApp = appName
                }
            case .splitBrowserWindows(let browser, _, _):
                if let browser, !browser.isEmpty {
                    lastBrowser = browser
                    lastApp = browser
                }
            case .splitApps(let leftApp, let rightApp):
                lastApp = rightApp.isEmpty ? leftApp : rightApp
            default:
                break
            }
        }
        lastCommandSummary = actions.map(\.summary).joined(separator: "; ")
    }

    /// Returns a compact live context string sent to the LLM planner.
    func snapshotForLLM() -> String {
        let frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown"
        let activeApp = (frontApp == "SkyRide") ? (lastApp ?? lastBrowser) : frontApp
        var lines = [
            "Frontmost app: \(activeApp)",
            "Last browser: \(lastBrowser)",
            "Connected displays: \(NSScreen.screens.count)"
        ]
        let apps = SystemController.installedAppNames()
        if !apps.isEmpty {
            lines.append("Installed apps on this Mac: \(apps.joined(separator: ", "))")
        }
        if let lastCommandSummary, !lastCommandSummary.isEmpty {
            lines.append("Previous action: \(lastCommandSummary)")
        }
        if let openTabs = BrowserController.openTabsSummary(browser: lastBrowser), !openTabs.isEmpty {
            lines.append("Open \(lastBrowser) windows:\n\(openTabs)")
        }
        return lines.joined(separator: "\n")
    }

    private func isBrowserName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("chrome") || lower.contains("safari") || lower.contains("brave") || lower.contains("arc") || lower.contains("edge")
    }
}
