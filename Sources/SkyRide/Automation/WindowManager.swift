import AppKit
import CoreGraphics
import Foundation

/// Handles precise macOS window sizing, tiling, and multi-monitor movement.
/// Correctly converts Cocoa visibleFrame coordinates to Quartz/AppleScript top-left
/// coordinates relative to the PRIMARY screen — so external monitors above/below/left/right
/// all position accurately.
enum WindowManager {
    struct Rect {
        let x: Int
        let y: Int
        let width: Int
        let height: Int

        var right: Int { x + width }
        var bottom: Int { y + height }
    }

    static func quartzVisibleFrame(for screen: NSScreen) -> Rect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let visible = screen.visibleFrame
        let x = Int(visible.minX.rounded())
        let y = Int((primaryHeight - visible.maxY).rounded())
        let w = Int(visible.width.rounded())
        let h = Int(visible.height.rounded())
        return Rect(x: x, y: y, width: w, height: h)
    }

    static func usableScreenFrame() -> Rect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else {
            return Rect(x: 0, y: 25, width: 1440, height: 875)
        }
        return quartzVisibleFrame(for: screen)
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let id = displayID(of: screen) else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }

    static func builtInScreen() -> NSScreen? {
        NSScreen.screens.first(where: { isBuiltIn($0) }) ?? NSScreen.screens.first
    }

    static func externalScreen() -> NSScreen? {
        NSScreen.screens.first(where: { !isBuiltIn($0) })
    }

    static func resolveScreen(for target: DisplayTarget, windowCenter: CGPoint? = nil) throws -> NSScreen {
        let screens = NSScreen.screens
        guard screens.count >= 2 else {
            throw AppleScriptError.executionFailed("Only one display is currently connected.")
        }

        switch target {
        case .external:
            if let ext = externalScreen() { return ext }
            // Fallback: pick whichever screen is not the primary
            return screens.last ?? screens[0]
        case .primary:
            return builtInScreen() ?? screens[0]
        case .other:
            if let center = windowCenter {
                for s in screens {
                    let q = quartzVisibleFrame(for: s)
                    let rect = CGRect(x: q.x, y: q.y, width: q.width, height: q.height)
                    if !rect.contains(center) {
                        return s
                    }
                }
            }
            return externalScreen() ?? screens.last ?? screens[0]
        }
    }

    static func frame(for position: WindowPosition, on screen: NSScreen? = nil, padding: Int = 4) -> Rect {
        let s = screen.map { quartzVisibleFrame(for: $0) } ?? usableScreenFrame()
        let halfW = s.width / 2
        let halfH = s.height / 2

        let raw: Rect
        switch position {
        case .leftHalf:
            raw = Rect(x: s.x, y: s.y, width: halfW, height: s.height)
        case .rightHalf:
            raw = Rect(x: s.x + halfW, y: s.y, width: s.width - halfW, height: s.height)
        case .topHalf:
            raw = Rect(x: s.x, y: s.y, width: s.width, height: halfH)
        case .bottomHalf:
            raw = Rect(x: s.x, y: s.y + halfH, width: s.width, height: s.height - halfH)
        case .topLeft:
            raw = Rect(x: s.x, y: s.y, width: halfW, height: halfH)
        case .topRight:
            raw = Rect(x: s.x + halfW, y: s.y, width: s.width - halfW, height: halfH)
        case .bottomLeft:
            raw = Rect(x: s.x, y: s.y + halfH, width: halfW, height: s.height - halfH)
        case .bottomRight:
            raw = Rect(x: s.x + halfW, y: s.y + halfH, width: s.width - halfW, height: s.height - halfH)
        case .full:
            raw = s
        case .center:
            let w = Int(Double(s.width) * 0.72)
            let h = Int(Double(s.height) * 0.78)
            raw = Rect(x: s.x + (s.width - w) / 2, y: s.y + (s.height - h) / 2, width: w, height: h)
        }

        return Rect(
            x: raw.x + padding,
            y: raw.y + padding,
            width: max(300, raw.width - padding * 2),
            height: max(200, raw.height - padding * 2)
        )
    }

    static func tile(appName: String?, position: WindowPosition, windowIndex: Int? = nil) throws {
        let targetApp = try resolveRunningAppName(requested: appName)
        let r = frame(for: position)
        let idx = windowIndex ?? 1
        let escapedApp = AppleScriptRunner.escape(targetApp)

        // Chrome/Safari/Finder support direct `bounds` scripting which needs no Accessibility permission!
        if isDirectBoundsScriptable(targetApp) {
            let script = """
            tell application "\(escapedApp)"
                activate
                if (count of windows) < \(idx) then
                    make new window
                end if
                set bounds of window \(idx) to {\(r.x), \(r.y), \(r.right), \(r.bottom)}
            end tell
            """
            do {
                try AppleScriptRunner.run(script)
                return
            } catch {
                // Fall through to System Events Accessibility approach
            }
        }

        let axScript = """
        tell application "\(escapedApp)" to activate
        delay 0.15
        tell application "System Events"
            tell process "\(escapedApp)"
                if (count of windows) ≥ \(idx) then
                    set position of window \(idx) to {\(r.x), \(r.y)}
                    set size of window \(idx) to {\(r.width), \(r.height)}
                else if (count of windows) ≥ 1 then
                    set position of window 1 to {\(r.x), \(r.y)}
                    set size of window 1 to {\(r.width), \(r.height)}
                else
                    error "No open window found for \(escapedApp)"
                end if
            end tell
        end tell
        """
        try AppleScriptRunner.run(axScript)
    }

    /// Tiles two browser windows cleanly side-by-side (left half + right half).
    static func splitBrowserWindows(browser: String, leftURL: String?, rightURL: String?) throws {
        let left = frame(for: .leftHalf)
        let right = frame(for: .rightHalf)
        let escapedBrowser = AppleScriptRunner.escape(browser)

        let leftURLClause = leftURL.map { "set URL of active tab of window 1 to \"\(AppleScriptRunner.escape($0))\"" } ?? ""
        let rightURLClause = rightURL.map { "set URL of active tab of window 2 to \"\(AppleScriptRunner.escape($0))\"" } ?? ""

        if browser.lowercased().contains("safari") {
            let safariLeft = leftURL.map { "set URL of current tab of window 1 to \"\(AppleScriptRunner.escape($0))\"" } ?? ""
            let safariRight = rightURL.map { "set URL of current tab of window 2 to \"\(AppleScriptRunner.escape($0))\"" } ?? ""
            let script = """
            tell application "Safari"
                activate
                delay 0.2
                repeat while (count of windows) < 2
                    make new document
                    delay 0.15
                end repeat
                set bounds of window 1 to {\(left.x), \(left.y), \(left.right), \(left.bottom)}
                set bounds of window 2 to {\(right.x), \(right.y), \(right.right), \(right.bottom)}
                \(safariLeft)
                \(safariRight)
            end tell
            """
            try AppleScriptRunner.run(script)
            return
        }

        let script = """
        tell application "\(escapedBrowser)"
            activate
            delay 0.2
            repeat while (count of windows) < 2
                make new window
                delay 0.18
            end repeat
            set bounds of window 1 to {\(left.x), \(left.y), \(left.right), \(left.bottom)}
            set bounds of window 2 to {\(right.x), \(right.y), \(right.right), \(right.bottom)}
            \(leftURLClause)
            \(rightURLClause)
        end tell
        """
        try AppleScriptRunner.run(script)
    }

    static func moveToDisplay(appName: String?, target: DisplayTarget, position: WindowPosition? = nil) throws {
        let targetApp = try resolveRunningAppName(requested: appName)
        let currentCenter = readFrontWindowCenter(appName: targetApp)
        let destScreen = try resolveScreen(for: target, windowCenter: currentCenter)
        let r = frame(for: position ?? .center, on: destScreen, padding: 8)
        let escapedApp = AppleScriptRunner.escape(targetApp)

        if isDirectBoundsScriptable(targetApp) {
            let script = """
            tell application "\(escapedApp)"
                activate
                if (count of windows) < 1 then
                    make new window
                end if
                set bounds of window 1 to {\(r.x), \(r.y), \(r.right), \(r.bottom)}
            end tell
            """
            do {
                try AppleScriptRunner.run(script)
                return
            } catch {
                // Fall through to System Events Accessibility approach
            }
        }

        let axScript = """
        tell application "\(escapedApp)" to activate
        delay 0.12
        tell application "System Events"
            tell process "\(escapedApp)"
                if (count of windows) ≥ 1 then
                    set position of window 1 to {\(r.x), \(r.y)}
                    set size of window 1 to {\(r.width), \(r.height)}
                else
                    error "No open window found for \(escapedApp)"
                end if
            end tell
        end tell
        """
        try AppleScriptRunner.run(axScript)
    }

    private static func readFrontWindowCenter(appName: String) -> CGPoint? {
        let escapedApp = AppleScriptRunner.escape(appName)
        if isDirectBoundsScriptable(appName) {
            if let raw = try? AppleScriptRunner.run("""
            tell application "\(escapedApp)"
                if (count of windows) ≥ 1 then
                    set b to bounds of window 1
                    return ((item 1 of b) as string) & "," & ((item 2 of b) as string) & "," & ((item 3 of b) as string) & "," & ((item 4 of b) as string)
                end if
            end tell
            """, timeout: 1.5) {
                let p = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if p.count == 4 {
                    return CGPoint(x: (p[0] + p[2]) / 2, y: (p[1] + p[3]) / 2)
                }
            }
        }
        return nil
    }

    static func splitTwoApps(leftApp: String, rightApp: String) throws {
        try SystemController.openApp(named: leftApp)
        try SystemController.openApp(named: rightApp)
        Thread.sleep(forTimeInterval: 0.35)
        try tile(appName: leftApp, position: .leftHalf, windowIndex: 1)
        try tile(appName: rightApp, position: .rightHalf, windowIndex: 1)
    }

    private static func isDirectBoundsScriptable(_ appName: String) -> Bool {
        let lower = appName.lowercased()
        return lower.contains("chrome") || lower.contains("safari") || lower.contains("brave") || lower.contains("arc") || lower.contains("edge") || lower == "finder"
    }

    private static func resolveRunningAppName(requested: String?) throws -> String {
        if let requested, !requested.isEmpty {
            return SystemController.resolveCanonicalAppName(requested)
        }
        let front = try AppleScriptRunner.run("""
        tell application "System Events"
            return name of first application process whose frontmost is true
        end tell
        """)
        if !front.isEmpty && front != "SkyRide" {
            return front
        }
        // If SkyRide is frontmost, pick the default browser
        return UserDefaults.standard.string(forKey: "skyride.browser.default") ?? "Google Chrome"
    }
}
