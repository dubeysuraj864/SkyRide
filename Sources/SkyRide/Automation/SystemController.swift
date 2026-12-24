import AppKit
import Foundation

/// Controls macOS apps, System Settings panes, Music/media, volume, dark mode,
/// screenshots, keyboard shortcuts, and text typing.
enum SystemController {
    private static let appAliases: [String: String] = [
        "chrome": "Google Chrome",
        "google chrome": "Google Chrome",
        "browser": "Google Chrome",
        "safari": "Safari",
        "code": "Visual Studio Code",
        "vs code": "Visual Studio Code",
        "vscode": "Visual Studio Code",
        "visual studio code": "Visual Studio Code",
        "cursor": "Cursor",
        "antigravity": "Antigravity IDE",
        "anti gravity": "Antigravity IDE",
        "antigravity ide": "Antigravity IDE",
        "anti gravity ide": "Antigravity IDE",
        "grok": "Grok Build",
        "grok build": "Grok Build",
        "whats app": "WhatsApp",
        "eqmac": "eqMac",
        "eq mac": "eqMac",
        "e q mac": "eqMac",
        "equalizer mac": "eqMac",
        "xcode": "Xcode",
        "terminal": "Terminal",
        "iterm": "iTerm",
        "settings": "System Settings",
        "system settings": "System Settings",
        "preferences": "System Settings",
        "music": "Music",
        "apple music": "Music",
        "spotify": "Spotify",
        "finder": "Finder",
        "notes": "Notes",
        "messages": "Messages",
        "mail": "Mail",
        "calendar": "Calendar",
        "reminders": "Reminders",
        "slack": "Slack",
        "figma": "Figma",
        "whatsapp": "WhatsApp",
        "claude": "Claude",
        "photos": "Photos",
        "preview": "Preview",
        "calculator": "Calculator"
    ]

    private static let settingsPanes: [String: String] = [
        "wifi": "x-apple.systempreferences:com.apple.wifi-settings-extension",
        "wi-fi": "x-apple.systempreferences:com.apple.wifi-settings-extension",
        "network": "x-apple.systempreferences:com.apple.Network-Settings.extension",
        "bluetooth": "x-apple.systempreferences:com.apple.BluetoothSettings",
        "sound": "x-apple.systempreferences:com.apple.Sound-Settings.extension",
        "audio": "x-apple.systempreferences:com.apple.Sound-Settings.extension",
        "display": "x-apple.systempreferences:com.apple.Displays-Settings.extension",
        "displays": "x-apple.systempreferences:com.apple.Displays-Settings.extension",
        "brightness": "x-apple.systempreferences:com.apple.Displays-Settings.extension",
        "battery": "x-apple.systempreferences:com.apple.Battery-Settings.extension",
        "appearance": "x-apple.systempreferences:com.apple.Appearance-Settings.extension",
        "wallpaper": "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension",
        "privacy": "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
        "security": "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
        "accessibility": "x-apple.systempreferences:com.apple.Accessibility-Settings.extension",
        "keyboard": "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
        "trackpad": "x-apple.systempreferences:com.apple.Trackpad-Settings.extension",
        "notifications": "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
        "general": "x-apple.systempreferences:com.apple.systempreferences.GeneralSettings",
        "storage": "x-apple.systempreferences:com.apple.settings.Storage",
        "dock": "x-apple.systempreferences:com.apple.Desktop-Settings.extension"
    ]

    /// Returns the live list of installed app names on this Mac so the AI planner
    /// always matches spoken app names accurately (eqMac, Antigravity IDE, Grok Build, etc.).
    static func installedAppNames() -> [String] {
        let fm = FileManager.default
        let dirs = ["/Applications", "/System/Applications", "\(NSHomeDirectory())/Applications"]
        var names = Set<String>()
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                names.insert(String(item.dropLast(4)))
            }
        }
        return names.sorted()
    }

    static func resolveCanonicalAppName(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let mapped = appAliases[lower] {
            return mapped
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func openApp(named rawName: String) throws {
        let canonical = resolveCanonicalAppName(rawName)
        if let url = locateAppURL(named: canonical) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
            return
        }

        // Fall back to `open -a`
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", canonical]
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw AppleScriptError.executionFailed("Could not find app \"\(canonical)\".")
        }
    }

    static func closeApp(named rawName: String) throws {
        let canonical = resolveCanonicalAppName(rawName)
        try AppleScriptRunner.run("tell application \"\(AppleScriptRunner.escape(canonical))\" to quit")
    }

    static func openSettings(pane: String?) throws {
        guard let pane, !pane.isEmpty else {
            try openApp(named: "System Settings")
            return
        }
        let lower = pane.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let urlString = settingsPanes[lower], let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
            return
        }
        for (key, urlString) in settingsPanes where lower.contains(key) {
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
                return
            }
        }
        try openApp(named: "System Settings")
    }

    static func mediaControl(_ command: MediaCommand, query: String?) throws {
        switch command {
        case .play:
            try AppleScriptRunner.run("""
            tell application "Music"
                play
            end tell
            """)
        case .pause:
            try AppleScriptRunner.run("""
            tell application "Music"
                pause
            end tell
            """)
        case .toggle:
            try AppleScriptRunner.run("""
            tell application "Music"
                playpause
            end tell
            """)
        case .next:
            try AppleScriptRunner.run("""
            tell application "Music"
                next track
            end tell
            """)
        case .previous:
            try AppleScriptRunner.run("""
            tell application "Music"
                previous track
            end tell
            """)
        case .searchAndPlay:
            if let query, !query.isEmpty {
                let escaped = AppleScriptRunner.escape(query)
                let script = """
                tell application "Music"
                    set results to search playlist "Library" for "\(escaped)"
                    if (count of results) > 0 then
                        play item 1 of results
                        return "library"
                    else
                        return "not_found"
                    end if
                end tell
                """
                let status = (try? AppleScriptRunner.run(script)) ?? "not_found"
                if status == "not_found" {
                    // Fallback: search & open on YouTube Music / YouTube
                    try BrowserController.search(query: "\(query) music", engine: "youtube", browser: nil)
                }
            } else {
                try AppleScriptRunner.run("tell application \"Music\" to play")
            }
        }
    }

    static func systemControl(_ command: SystemCommand, value: Int?) throws {
        switch command {
        case .volumeUp:
            try AppleScriptRunner.run("set volume output volume ((output volume of (get volume settings)) + 15)")
        case .volumeDown:
            try AppleScriptRunner.run("set volume output volume ((output volume of (get volume settings)) - 15)")
        case .setVolume:
            let level = min(max(value ?? 50, 0), 100)
            try AppleScriptRunner.run("set volume output volume \(level)")
        case .mute:
            try AppleScriptRunner.run("set volume with output muted")
        case .unmute:
            try AppleScriptRunner.run("set volume without output muted")
        case .darkModeToggle:
            try AppleScriptRunner.run("""
            tell application "System Events"
                tell appearance preferences
                    set dark mode to not dark mode
                end tell
            end tell
            """)
        case .darkModeOn:
            try AppleScriptRunner.run("""
            tell application "System Events"
                tell appearance preferences
                    set dark mode to true
                end tell
            end tell
            """)
        case .darkModeOff:
            try AppleScriptRunner.run("""
            tell application "System Events"
                tell appearance preferences
                    set dark mode to false
                end tell
            end tell
            """)
        case .screenshot:
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? "/tmp"
            let fileName = "SkyRide-Screenshot-\(Int(Date().timeIntervalSince1970)).png"
            let path = "\(desktop)/\(fileName)"
            try runTool("/usr/sbin/screencapture", args: ["-x", path])
        case .screenshotSelection:
            try runTool("/usr/sbin/screencapture", args: ["-i", "-c"])
        case .lockScreen:
            try AppleScriptRunner.run("""
            tell application "System Events" to keystroke "q" using {control down, command down}
            """)
        case .sleepDisplay:
            try runTool("/usr/bin/pmset", args: ["displaysleepnow"])
        case .showDesktop:
            try AppleScriptRunner.run("""
            tell application "System Events" to key code 103
            """)
        case .missionControl:
            try AppleScriptRunner.run("""
            tell application "System Events" to key code 126 using {control down}
            """)
        case .appExpose:
            try AppleScriptRunner.run("""
            tell application "System Events" to key code 125 using {control down}
            """)
        case .minimizeWindow:
            try AppleScriptRunner.run("""
            tell application "System Events" to keystroke "m" using {command down}
            """)
        case .quitFrontApp:
            try AppleScriptRunner.run("""
            tell application "System Events" to keystroke "q" using {command down}
            """)
        }
    }

    static func sendKeyShortcut(_ shortcut: String) throws {
        let parts = shortcut.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last else { return }

        var mods: [String] = []
        for part in parts.dropLast() {
            switch part {
            case "cmd", "command", "⌘": mods.append("command down")
            case "shift", "⇧": mods.append("shift down")
            case "opt", "option", "alt", "⌥": mods.append("option down")
            case "ctrl", "control", "⌃": mods.append("control down")
            default: break
            }
        }
        let modList = mods.isEmpty ? "" : " using {\(mods.joined(separator: ", "))}"

        let specialCodes: [String: Int] = [
            "enter": 36, "return": 36, "tab": 48, "space": 49,
            "escape": 53, "esc": 53, "delete": 51, "backspace": 51,
            "left": 123, "right": 124, "down": 125, "up": 126
        ]

        if let code = specialCodes[key] {
            try AppleScriptRunner.run("tell application \"System Events\" to key code \(code)\(modList)")
        } else {
            try AppleScriptRunner.run("tell application \"System Events\" to keystroke \"\(AppleScriptRunner.escape(key))\"\(modList)")
        }
    }

    static func typeText(_ text: String) throws {
        try AppleScriptRunner.run("tell application \"System Events\" to keystroke \"\(AppleScriptRunner.escape(text))\"")
    }

    @discardableResult
    static func runShell(_ command: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw AppleScriptError.executionFailed(stderr.isEmpty ? "Command failed (\(process.terminationStatus))" : stderr)
        }
        return stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func runTool(_ path: String, args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw AppleScriptError.executionFailed("Tool \(path) exited with \(process.terminationStatus)")
        }
    }

    private static func locateAppURL(named name: String) -> URL? {
        let fm = FileManager.default
        let searchDirs = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "\(NSHomeDirectory())/Applications"
        ]

        // Exact match first
        for dir in searchDirs {
            let exact = URL(fileURLWithPath: "\(dir)/\(name).app")
            if fm.fileExists(atPath: exact.path) {
                return exact
            }
        }

        // Case-insensitive + space/symbol-insensitive fuzzy match
        // Handles Speech Recognition splitting words like "anti gravity" -> "Antigravity IDE"
        let lower = name.lowercased()
        let compact = normalizeAppToken(name)
        var containsMatch: URL?
        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let appBase = String(item.dropLast(4))
                let appLower = appBase.lowercased()
                let appCompact = normalizeAppToken(appBase)
                if appLower == lower || appCompact == compact {
                    return URL(fileURLWithPath: "\(dir)/\(item)")
                }
                if containsMatch == nil && (appLower.contains(lower) || (!compact.isEmpty && appCompact.contains(compact))) {
                    containsMatch = URL(fileURLWithPath: "\(dir)/\(item)")
                }
            }
        }
        return containsMatch
    }

    private static func normalizeAppToken(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: ".", with: "")
    }
}
