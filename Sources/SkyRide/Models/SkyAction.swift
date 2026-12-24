import Foundation

/// A single executable action produced by the local parser or LLM planner.
enum SkyAction: Codable, Equatable, Sendable {
    case openApp(name: String)
    case closeApp(name: String)
    case openURL(url: String, browser: String?)
    case searchWeb(query: String, engine: String, browser: String?)
    case openSettingsPane(pane: String?)

    // Browser navigation & tabs
    case browserTab(command: BrowserTabCommand, browser: String?)
    case browserNavigate(command: BrowserNavCommand, browser: String?)
    case browserScroll(direction: ScrollDirection, amount: Int, browser: String?)
    case browserClick(target: String, browser: String?)
    case browserType(text: String, submit: Bool, browser: String?)
    case browserFind(query: String, browser: String?)
    case closeWindowMatching(query: String, browser: String?)
    case closeTabMatching(query: String, browser: String?)
    case focusTabMatching(query: String, browser: String?)
    case openResult(index: Int, browser: String?)

    // Window tiling & split screen
    case tileWindow(appName: String?, position: WindowPosition, windowIndex: Int?)
    case splitBrowserWindows(browser: String?, leftURL: String?, rightURL: String?)
    case splitApps(leftApp: String, rightApp: String)
    case moveWindowToDisplay(appName: String?, target: DisplayTarget, position: WindowPosition?)

    // Media & music
    case mediaControl(command: MediaCommand, query: String?)

    // System controls
    case systemControl(command: SystemCommand, value: Int?)
    case keyShortcut(keys: String)
    case typeText(text: String)
    case selectUIItem(ordinal: ScreenInteraction.Ordinal, appHint: String?)
    case shellCommand(command: String)
    case speak(text: String)

    var summary: String {
        switch self {
        case .openApp(let name):
            return "Open \(name)"
        case .closeApp(let name):
            return "Quit \(name)"
        case .openURL(let url, let browser):
            return "Open \(url) in \(browser ?? "browser")"
        case .searchWeb(let query, let engine, _):
            return "Search \(engine) for \"\(query)\""
        case .openSettingsPane(let pane):
            if let pane, !pane.isEmpty {
                return "Open Settings: \(pane)"
            }
            return "Open System Settings"
        case .browserTab(let command, _):
            return "Browser tab: \(command.rawValue)"
        case .browserNavigate(let command, _):
            return "Browser: \(command.rawValue)"
        case .browserScroll(let direction, _, _):
            return "Scroll \(direction.rawValue)"
        case .browserClick(let target, _):
            return "Click \"\(target)\""
        case .browserType(let text, let submit, _):
            return submit ? "Type \"\(text)\" & enter" : "Type \"\(text)\""
        case .browserFind(let query, _):
            return "Find \"\(query)\" in page"
        case .closeWindowMatching(let query, _):
            return "Close window matching \"\(query)\""
        case .closeTabMatching(let query, _):
            return "Close tab matching \"\(query)\""
        case .focusTabMatching(let query, _):
            return "Switch to \"\(query)\""
        case .openResult(let index, _):
            return "Open result #\(index)"
        case .tileWindow(let appName, let position, let windowIndex):
            let target = appName ?? "active window"
            let idx = windowIndex.map { " #\($0)" } ?? ""
            return "Tile \(target)\(idx) → \(position.displayName)"
        case .splitBrowserWindows(let browser, _, _):
            return "Split two \(browser ?? "Chrome") windows side by side"
        case .splitApps(let leftApp, let rightApp):
            return "Split \(leftApp) (left) & \(rightApp) (right)"
        case .moveWindowToDisplay(let appName, let target, let position):
            let app = appName ?? "active window"
            let pos = position.map { " (\($0.displayName))" } ?? ""
            return "Move \(app) to \(target.displayName)\(pos)"
        case .mediaControl(let command, let query):
            if let query, !query.isEmpty {
                return "Music: \(command.rawValue) \"\(query)\""
            }
            return "Music: \(command.rawValue)"
        case .systemControl(let command, let value):
            if let value {
                return "\(command.displayName): \(value)"
            }
            return command.displayName
        case .keyShortcut(let keys):
            return "Press \(keys)"
        case .typeText(let text):
            return "Type \"\(text)\""
        case .selectUIItem(let ordinal, let appHint):
            return "Select \(ordinal.rawValue) in \(appHint ?? "screen")"
        case .shellCommand(let command):
            return "Run shell: \(command)"
        case .speak(let text):
            return text
        }
    }
}

enum BrowserTabCommand: String, Codable, Sendable {
    case newTab = "new tab"
    case closeTab = "close tab"
    case nextTab = "next tab"
    case previousTab = "previous tab"
    case newWindow = "new window"
    case duplicateTab = "duplicate tab"
    case reopenTab = "reopen tab"
}

enum BrowserNavCommand: String, Codable, Sendable {
    case back
    case forward
    case reload
    case focusAddressBar = "focus address bar"
    case zoomIn = "zoom in"
    case zoomOut = "zoom out"
    case zoomReset = "reset zoom"
}

enum ScrollDirection: String, Codable, Sendable {
    case down
    case up
    case top
    case bottom
}

enum DisplayTarget: String, Codable, Sendable {
    case external
    case primary
    case other

    var displayName: String {
        switch self {
        case .external: return "external monitor"
        case .primary: return "MacBook display"
        case .other: return "other display"
        }
    }
}

enum WindowPosition: String, Codable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case full
    case center

    var displayName: String {
        switch self {
        case .leftHalf: return "left half"
        case .rightHalf: return "right half"
        case .topHalf: return "top half"
        case .bottomHalf: return "bottom half"
        case .topLeft: return "top left"
        case .topRight: return "top right"
        case .bottomLeft: return "bottom left"
        case .bottomRight: return "bottom right"
        case .full: return "full screen fit"
        case .center: return "center"
        }
    }
}

enum MediaCommand: String, Codable, Sendable {
    case play
    case pause
    case toggle
    case next
    case previous
    case searchAndPlay
}

enum SystemCommand: String, Codable, Sendable {
    case volumeUp
    case volumeDown
    case setVolume
    case mute
    case unmute
    case darkModeToggle
    case darkModeOn
    case darkModeOff
    case screenshot
    case screenshotSelection
    case lockScreen
    case sleepDisplay
    case showDesktop
    case missionControl
    case appExpose
    case minimizeWindow
    case quitFrontApp

    var displayName: String {
        switch self {
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .setVolume: return "Set volume"
        case .mute: return "Mute audio"
        case .unmute: return "Unmute audio"
        case .darkModeToggle: return "Toggle Dark Mode"
        case .darkModeOn: return "Enable Dark Mode"
        case .darkModeOff: return "Disable Dark Mode"
        case .screenshot: return "Take screenshot"
        case .screenshotSelection: return "Capture selection"
        case .lockScreen: return "Lock screen"
        case .sleepDisplay: return "Sleep display"
        case .showDesktop: return "Show desktop"
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .minimizeWindow: return "Minimize window"
        case .quitFrontApp: return "Quit front app"
        }
    }
}

struct ActionPlan: Sendable {
    let actions: [SkyAction]
    let reply: String
    let source: PlanSource
    /// Only speak aloud when clarifying, confused, or answering a direct question.
    /// Concrete commands execute silently with a subtle visual pill.
    let shouldSpeakReply: Bool

    init(actions: [SkyAction], reply: String, source: PlanSource, shouldSpeakReply: Bool = false) {
        self.actions = actions
        self.reply = reply
        self.source = source
        self.shouldSpeakReply = shouldSpeakReply
    }
}

enum PlanSource: String, Sendable {
    case local = "Local"
    case gemini = "Gemini"
    case openai = "OpenAI"
    case ollama = "Ollama"
}

struct ExecutionStep: Identifiable, Sendable {
    let id = UUID()
    let title: String
    var status: StepStatus
    var detail: String?

    enum StepStatus: Sendable {
        case pending
        case running
        case success
        case failed
    }
}
