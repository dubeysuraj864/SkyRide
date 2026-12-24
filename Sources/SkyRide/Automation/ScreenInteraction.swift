import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Precise native macOS UI & positional interaction helper.
/// Handles Chrome's native "Who's using Chrome?" profile picker (first/middle/second/third/right/guest/add)
/// as well as generic relative clicks, scrolling, and keyboard navigation.
enum ScreenInteraction {
    enum Ordinal: String, Codable, Sendable {
        case first
        case second
        case middle
        case third
        case fourth
        case last
        case left
        case right
        case guest
        case add
    }

    static func selectProfileOrItem(_ ordinal: Ordinal, appHint: String? = nil) throws {
        let targetApp = SystemController.resolveCanonicalAppName(appHint ?? "Google Chrome")

        // Bring target app to front first
        _ = try? AppleScriptRunner.run("tell application \"\(AppleScriptRunner.escape(targetApp))\" to activate")
        Thread.sleep(forTimeInterval: 0.15)

        // Read front window geometry via System Events (works for Chrome profile picker & native windows)
        let geom = try getFrontWindowGeometry(appName: targetApp)

        // Try native Chrome profile picker coordinates (4-card centered layout: [Profile1][Profile2][Profile3][Add])
        let point: CGPoint
        if targetApp.lowercased().contains("chrome") {
            let yRatio: CGFloat = (ordinal == .guest) ? 0.905 : 0.545
            let xRatio: CGFloat
            switch ordinal {
            case .first, .left:
                xRatio = 0.24
            case .second, .middle:
                xRatio = 0.415
            case .third:
                xRatio = 0.585
            case .fourth, .last, .add:
                xRatio = 0.755
            case .right:
                xRatio = 0.585
            case .guest:
                xRatio = 0.135
            }
            point = CGPoint(x: geom.origin.x + geom.width * xRatio, y: geom.origin.y + geom.height * yRatio)
        } else {
            let yRatio: CGFloat = 0.52
            let xRatio: CGFloat
            switch ordinal {
            case .first, .left: xRatio = 0.25
            case .second, .middle: xRatio = 0.50
            case .third, .right: xRatio = 0.75
            case .fourth, .last: xRatio = 0.80
            case .guest: xRatio = 0.15
            case .add: xRatio = 0.85
            }
            point = CGPoint(x: geom.origin.x + geom.width * xRatio, y: geom.origin.y + geom.height * yRatio)
        }

        // First try Accessibility click if a matching button/card element exists
        if tryAccessibilityClick(appName: targetApp, ordinal: ordinal) {
            return
        }

        // Otherwise click the precise computed screen coordinate using CoreGraphics
        try clickAt(point)
    }

    static func clickAt(_ point: CGPoint) throws {
        guard let move = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ),
        let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ),
        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            throw AppleScriptError.executionFailed("Could not synthesize mouse click.")
        }

        move.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.04)
        down.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.05)
        up.post(tap: .cghidEventTap)
    }

    private static func getFrontWindowGeometry(appName: String) throws -> CGRect {
        let escaped = AppleScriptRunner.escape(appName)
        let raw = try AppleScriptRunner.run("""
        tell application "System Events"
            tell process "\(escaped)"
                set {px, py} to position of window 1
                set {sx, sy} to size of window 1
                return (px as string) & "," & (py as string) & "," & (sx as string) & "," & (sy as string)
            end tell
        end tell
        """)
        let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else {
            throw AppleScriptError.executionFailed("Could not read \(appName) window bounds.")
        }
        return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    /// Best-effort Accessibility click for named items (e.g. Guest mode, Add).
    private static func tryAccessibilityClick(appName: String, ordinal: Ordinal) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let targetName: String?
        switch ordinal {
        case .guest: targetName = "Guest mode"
        case .add: targetName = "Add"
        default: targetName = nil
        }
        guard let targetName else { return false }

        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            ($0.localizedName ?? "").localizedCaseInsensitiveContains(appName)
        }) else {
            return false
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var windowsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let windows = windowsValue as? [AXUIElement],
              let firstWindow = windows.first else {
            return false
        }

        if let match = findElement(in: firstWindow, matchingTitle: targetName, depth: 0) {
            return AXUIElementPerformAction(match, kAXPressAction as CFString) == .success
        }
        return false
    }

    private static func findElement(in root: AXUIElement, matchingTitle target: String, depth: Int) -> AXUIElement? {
        guard depth < 8 else { return nil }

        var titleValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXTitleAttribute as CFString, &titleValue) == .success,
           let title = titleValue as? String,
           title.localizedCaseInsensitiveContains(target) {
            return root
        }

        var descValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXDescriptionAttribute as CFString, &descValue) == .success,
           let desc = descValue as? String,
           desc.localizedCaseInsensitiveContains(target) {
            return root
        }

        var childrenValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &childrenValue) == .success,
           let children = childrenValue as? [AXUIElement] {
            for child in children {
                if let found = findElement(in: child, matchingTitle: target, depth: depth + 1) {
                    return found
                }
            }
        }
        return nil
    }
}
