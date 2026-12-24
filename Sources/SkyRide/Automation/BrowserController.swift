import CoreGraphics
import Foundation

/// Full browser automation for Google Chrome (with Safari fallback):
/// open URLs, search engines, tab management, back/forward/reload,
/// smooth scrolling, and in-page click/type/find via JS Apple Events.
enum BrowserController {
    static func resolvedBrowser(_ requested: String?) -> String {
        if let requested, !requested.isEmpty {
            return SystemController.resolveCanonicalAppName(requested)
        }
        let preferred = UserDefaults.standard.string(forKey: "skyride.browser.default") ?? "Google Chrome"
        return preferred.isEmpty ? "Google Chrome" : preferred
    }

    static func openURL(_ rawURL: String, browser requestedBrowser: String?) throws {
        let urlString = normalizeURL(rawURL)
        let browser = resolvedBrowser(requestedBrowser)
        let escapedURL = AppleScriptRunner.escape(urlString)
        let escapedBrowser = AppleScriptRunner.escape(browser)

        if browser.lowercased().contains("safari") {
            let script = """
            tell application "Safari"
                activate
                if (count of windows) = 0 then
                    make new document with properties {URL:"\(escapedURL)"}
                else
                    tell window 1 to set current tab to (make new tab with properties {URL:"\(escapedURL)"})
                end if
            end tell
            """
            try AppleScriptRunner.run(script)
            return
        }

        let script = """
        tell application "\(escapedBrowser)"
            activate
            if (count of windows) = 0 then
                make new window
                set URL of active tab of window 1 to "\(escapedURL)"
            else
                tell front window to make new tab with properties {URL:"\(escapedURL)"}
            end if
        end tell
        """
        try AppleScriptRunner.run(script)
    }

    static func search(query: String, engine: String, browser: String?) throws {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let url: String
        switch engine.lowercased() {
        case "youtube", "yt":
            url = "https://www.youtube.com/results?search_query=\(encoded)"
        case "github", "gh":
            url = "https://github.com/search?q=\(encoded)"
        case "duckduckgo", "ddg":
            url = "https://duckduckgo.com/?q=\(encoded)"
        case "stackoverflow", "so":
            url = "https://stackoverflow.com/search?q=\(encoded)"
        case "maps":
            url = "https://www.google.com/maps/search/\(encoded)"
        case "reddit":
            url = "https://www.reddit.com/search/?q=\(encoded)"
        case "amazon":
            url = "https://www.amazon.com/s?k=\(encoded)"
        case "wikipedia", "wiki":
            url = "https://en.wikipedia.org/wiki/Special:Search?search=\(encoded)"
        case "twitter", "x":
            url = "https://x.com/search?q=\(encoded)"
        case "linkedin":
            url = "https://www.linkedin.com/search/results/all/?keywords=\(encoded)"
        default:
            url = "https://www.google.com/search?q=\(encoded)"
        }
        try openURL(url, browser: browser)
    }

    static func tabCommand(_ command: BrowserTabCommand, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedBrowser = AppleScriptRunner.escape(browser)

        if browser.lowercased().contains("safari") {
            let body: String
            switch command {
            case .newTab:
                body = "tell window 1 to set current tab to (make new tab)"
            case .closeTab:
                body = "close current tab of window 1"
            case .nextTab:
                body = "tell window 1 to set current tab to tab ((index of current tab) mod (count of tabs) + 1)"
            case .previousTab:
                body = "tell window 1 to set current tab to tab (((index of current tab) - 2 + (count of tabs)) mod (count of tabs) + 1)"
            case .newWindow:
                body = "make new document"
            case .duplicateTab:
                body = "set u to URL of current tab of window 1\ntell window 1 to set current tab to (make new tab with properties {URL:u})"
            case .reopenTab:
                body = "tell application \"System Events\" to keystroke \"t\" using {command down, shift down}"
            }
            try AppleScriptRunner.run("""
            tell application "Safari"
                activate
                \(body)
            end tell
            """)
            return
        }

        let body: String
        switch command {
        case .newTab:
            body = "if (count of windows) = 0 then\nmake new window\nelse\ntell front window to make new tab\nend if"
        case .closeTab:
            body = "close active tab of front window"
        case .nextTab:
            body = """
            tell front window
                set i to active tab index
                set n to count of tabs
                set active tab index to (i mod n) + 1
            end tell
            """
        case .previousTab:
            body = """
            tell front window
                set i to active tab index
                set n to count of tabs
                set active tab index to ((i - 2 + n) mod n) + 1
            end tell
            """
        case .newWindow:
            body = "make new window"
        case .duplicateTab:
            body = """
            set u to URL of active tab of front window
            tell front window to make new tab with properties {URL:u}
            """
        case .reopenTab:
            body = "tell application \"System Events\" to keystroke \"t\" using {command down, shift down}"
        }

        try AppleScriptRunner.run("""
        tell application "\(escapedBrowser)"
            activate
            \(body)
        end tell
        """)
    }

    static func navigate(_ command: BrowserNavCommand, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedBrowser = AppleScriptRunner.escape(browser)

        switch command {
        case .back:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)"
                activate
                \(browser.lowercased().contains("safari") ? "do JavaScript \"history.back()\" in current tab of front window" : "go back active tab of front window")
            end tell
            """)
        case .forward:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)"
                activate
                \(browser.lowercased().contains("safari") ? "do JavaScript \"history.forward()\" in current tab of front window" : "go forward active tab of front window")
            end tell
            """)
        case .reload:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)"
                activate
                \(browser.lowercased().contains("safari") ? "do JavaScript \"location.reload()\" in current tab of front window" : "reload active tab of front window")
            end tell
            """)
        case .focusAddressBar:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)" to activate
            delay 0.08
            tell application "System Events" to keystroke "l" using {command down}
            """)
        case .zoomIn:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)" to activate
            delay 0.08
            tell application "System Events" to keystroke "+" using {command down}
            """)
        case .zoomOut:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)" to activate
            delay 0.08
            tell application "System Events" to keystroke "-" using {command down}
            """)
        case .zoomReset:
            try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)" to activate
            delay 0.08
            tell application "System Events" to keystroke "0" using {command down}
            """)
        }
    }

    static func scroll(direction: ScrollDirection, amount: Int = 520, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let js: String
        switch direction {
        case .down:
            js = "window.scrollBy({top: \(amount), behavior: 'smooth'});"
        case .up:
            js = "window.scrollBy({top: -\(amount), behavior: 'smooth'});"
        case .top:
            js = "window.scrollTo({top: 0, behavior: 'smooth'});"
        case .bottom:
            js = "window.scrollTo({top: document.body.scrollHeight, behavior: 'smooth'});"
        }

        do {
            try executeJS(js, in: browser)
        } catch {
            // Fallback to keyboard scroll if "Allow JavaScript from Apple Events" is disabled
            let keyCode: Int
            switch direction {
            case .down: keyCode = 49 // Space
            case .up: keyCode = 49   // Shift+Space
            case .top: keyCode = 126 // Up arrow with Cmd
            case .bottom: keyCode = 125 // Down arrow with Cmd
            }
            let modifiers: String
            switch direction {
            case .down: modifiers = "{}"
            case .up: modifiers = "{shift down}"
            case .top, .bottom: modifiers = "{command down}"
            }
            try AppleScriptRunner.run("""
            tell application "\(AppleScriptRunner.escape(browser))" to activate
            delay 0.08
            tell application "System Events" to key code \(keyCode) using \(modifiers)
            """)
        }
    }

    static func clickElement(matching target: String, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedTarget = target
            .lowercased()
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")

        let js = """
        (function(){
          const q = '\(escapedTarget)';
          const candidates = Array.from(document.querySelectorAll('a, button, [role="button"], input[type="submit"], input[type="button"], [tabindex]'));
          let match = candidates.find(el => (el.innerText || el.value || el.getAttribute('aria-label') || '').trim().toLowerCase() === q);
          if (!match) {
            match = candidates.find(el => (el.innerText || el.value || el.getAttribute('aria-label') || '').trim().toLowerCase().includes(q));
          }
          if (match) {
            match.scrollIntoView({block:'center', behavior:'smooth'});
            match.click();
            return 'clicked:' + (match.innerText || match.value || match.getAttribute('aria-label') || 'element').trim().slice(0,40);
          }
          return 'not_found';
        })();
        """
        let result = try executeJS(js, in: browser)
        if result == "not_found" {
            throw AppleScriptError.executionFailed("Could not find clickable element matching \"\(target)\".")
        }
    }

    static func typeIntoFocused(text: String, submit: Bool, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        try AppleScriptRunner.run("""
        tell application "\(AppleScriptRunner.escape(browser))" to activate
        delay 0.08
        tell application "System Events"
            keystroke "\(AppleScriptRunner.escape(text))"
            \(submit ? "key code 36" : "")
        end tell
        """)
    }

    static func findInPage(query: String, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        try AppleScriptRunner.run("""
        tell application "\(AppleScriptRunner.escape(browser))" to activate
        delay 0.08
        tell application "System Events"
            keystroke "f" using {command down}
            delay 0.08
            keystroke "\(AppleScriptRunner.escape(query))"
            key code 36
        end tell
        """)
    }

    /// Closes the first browser window that contains a tab whose title or URL matches `query` (or whose window title matches).
    static func closeWindowMatching(query: String, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedQuery = AppleScriptRunner.escape(query.lowercased())
        let escapedBrowser = AppleScriptRunner.escape(browser)

        if browser.lowercased().contains("safari") {
            let result = try AppleScriptRunner.run("""
            tell application "Safari"
                repeat with w in (every window)
                    try
                        set wName to name of w
                        if wName contains "\(escapedQuery)" then
                            close w
                            return "closed"
                        end if
                        repeat with t in (every tab of w)
                            set tURL to ""
                            set tName to ""
                            try
                                set tURL to URL of t
                            end try
                            try
                                set tName to name of t
                            end try
                            if (my lowerCase(tURL) contains "\(escapedQuery)") or (my lowerCase(tName) contains "\(escapedQuery)") then
                                close w
                                return "closed"
                            end if
                        end repeat
                    end try
                end repeat
                return "not_found"
            end tell
            on lowerCase(str)
                return do shell script "printf %s " & quoted form of str & " | tr '[:upper:]' '[:lower:]'"
            end lowerCase
            """)
            if result != "closed" {
                throw AppleScriptError.executionFailed("No Safari window matching \"\(query)\".")
            }
            return
        }

        let result = try AppleScriptRunner.run("""
        tell application "\(escapedBrowser)"
            set windowCount to count of windows
            repeat with wi from windowCount to 1 by -1
                try
                    set w to window wi
                    set wTitle to (title of w as string)
                    if (my lowerText(wTitle) contains "\(escapedQuery)") then
                        close w
                        return "closed"
                    end if
                    set tabCount to count of tabs of w
                    repeat with ti from 1 to tabCount
                        set t to tab ti of w
                        set tTitle to ""
                        set tURL to ""
                        try
                            set tTitle to (title of t as string)
                        end try
                        try
                            set tURL to (URL of t as string)
                        end try
                        if (my lowerText(tTitle) contains "\(escapedQuery)") or (my lowerText(tURL) contains "\(escapedQuery)") then
                            close w
                            return "closed"
                        end if
                    end repeat
                end try
            end repeat
            return "not_found"
        end tell
        on lowerText(s)
            return do shell script "printf %s " & quoted form of s & " | tr '[:upper:]' '[:lower:]'"
        end lowerText
        """)

        if result != "closed" {
            // Secondary fallback: match window title via System Events (covers native/profile windows too)
            let axResult = try? AppleScriptRunner.run("""
            tell application "System Events"
                tell process "\(escapedBrowser)"
                    repeat with w in (every window)
                        try
                            set n to name of w as string
                            if (do shell script "printf %s " & quoted form of n & " | tr '[:upper:]' '[:lower:]'") contains "\(escapedQuery)" then
                                click (first button of w whose subrole is "AXCloseButton")
                                return "closed"
                            end if
                        end try
                    end repeat
                    return "not_found"
                end tell
            end tell
            """)
            if axResult != "closed" {
                throw AppleScriptError.executionFailed("No \(browser) window found with \"\(query)\".")
            }
        }
    }

    /// Closes the first browser tab whose title or URL matches `query`.
    static func closeTabMatching(query: String, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedQuery = AppleScriptRunner.escape(query.lowercased())
        let escapedBrowser = AppleScriptRunner.escape(browser)

        let result = try AppleScriptRunner.run("""
        tell application "\(escapedBrowser)"
            repeat with w in (every window)
                try
                    repeat with ti from (count of tabs of w) to 1 by -1
                        set t to tab ti of w
                        set tTitle to ""
                        set tURL to ""
                        try
                            set tTitle to (title of t as string)
                        end try
                        try
                            set tURL to (URL of t as string)
                        end try
                        if (my lowerText(tTitle) contains "\(escapedQuery)") or (my lowerText(tURL) contains "\(escapedQuery)") then
                            close t
                            return "closed"
                        end if
                    end repeat
                end try
            end repeat
            return "not_found"
        end tell
        on lowerText(s)
            return do shell script "printf %s " & quoted form of s & " | tr '[:upper:]' '[:lower:]'"
        end lowerText
        """)

        if result != "closed" {
            throw AppleScriptError.executionFailed("No tab found matching \"\(query)\".")
        }
    }

    /// Switches to and activates the first browser window & tab matching `query`.
    static func focusTabMatching(query: String, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let escapedQuery = AppleScriptRunner.escape(query.lowercased())
        let escapedBrowser = AppleScriptRunner.escape(browser)

        let result = try AppleScriptRunner.run("""
        tell application "\(escapedBrowser)"
            repeat with wi from 1 to (count of windows)
                try
                    set w to window wi
                    repeat with ti from 1 to (count of tabs of w)
                        set t to tab ti of w
                        set tTitle to ""
                        set tURL to ""
                        try
                            set tTitle to (title of t as string)
                        end try
                        try
                            set tURL to (URL of t as string)
                        end try
                        if (my lowerText(tTitle) contains "\(escapedQuery)") or (my lowerText(tURL) contains "\(escapedQuery)") then
                            set active tab index of w to ti
                            set index of w to 1
                            activate
                            return "focused"
                        end if
                    end repeat
                end try
            end repeat
            return "not_found"
        end tell
        on lowerText(s)
            return do shell script "printf %s " & quoted form of s & " | tr '[:upper:]' '[:lower:]'"
        end lowerText
        """)

        if result != "focused" {
            throw AppleScriptError.executionFailed("No tab found matching \"\(query)\".")
        }
    }

    /// Returns a compact list of open Chrome windows/tabs for LLM context (fast 1.2s timeout).
    static func openTabsSummary(browser: String = "Google Chrome") -> String? {
        let escapedBrowser = AppleScriptRunner.escape(browser)
        return try? AppleScriptRunner.run("""
        tell application "System Events"
            if not (exists process "\(escapedBrowser)") then return ""
        end tell
        tell application "\(escapedBrowser)"
            set out to {}
            repeat with wi from 1 to (count of windows)
                try
                    set w to window wi
                    set t to active tab of w
                    set end of out to "W" & wi & ": " & (title of t as string) & " (" & (URL of t as string) & ")"
                end try
            end repeat
            set AppleScript's text item delimiters to "\\n"
            return out as string
        end tell
        """, timeout: 1.5)
    }

    /// Opens the Nth (1-indexed) video or search result in the active browser tab.
    /// Uses JS for exact ad-free link selection on YouTube/Google, with coordinate click fallback
    /// if Chrome's "Allow JavaScript from Apple Events" setting is disabled.
    static func openResult(index: Int, browser requestedBrowser: String?) throws {
        let browser = resolvedBrowser(requestedBrowser)
        let idx = max(1, index) - 1

        let js = """
        (function(){
          const host = location.hostname.toLowerCase();
          let links = [];
          if (host.includes('youtube.com')) {
            links = Array.from(document.querySelectorAll('ytd-video-renderer a#video-title, ytd-rich-item-renderer a#video-title-link'))
              .filter(el => el.href && el.href.includes('/watch'));
          } else if (host.includes('google.')) {
            links = Array.from(document.querySelectorAll('#search a h3, #rso a h3'))
              .map(h => h.closest('a'))
              .filter(Boolean);
          } else {
            links = Array.from(document.querySelectorAll('main a, article a, h2 a, h3 a'))
              .filter(el => el.href && el.innerText.trim().length > 3);
          }
          const target = links[\(idx)];
          if (target) {
            target.scrollIntoView({block:'center', behavior:'instant'});
            location.href = target.href;
            return 'opened:' + (target.innerText || '').trim().slice(0, 40);
          }
          return 'not_found';
        })();
        """

        do {
            let result = try executeJS(js, in: browser)
            if result.hasPrefix("opened:") {
                return
            }
            if result == "not_found" {
                throw AppleScriptError.executionFailed("Could not find result #\(index) on this page.")
            }
        } catch {
            // Fallback when "Allow JavaScript from Apple Events" is turned off in Chrome.
            // Use Chrome's direct `bounds of window 1` (NO System Events / Accessibility needed!).
            let escapedBrowser = AppleScriptRunner.escape(browser)
            let raw = try AppleScriptRunner.run("""
            tell application "\(escapedBrowser)"
                activate
                set b to bounds of window 1
                return ((item 1 of b) as string) & "," & ((item 2 of b) as string) & "," & ((item 3 of b) as string) & "," & ((item 4 of b) as string)
            end tell
            """)
            let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 4 else {
                throw AppleScriptError.executionFailed("Could not read \(browser) window bounds.")
            }
            let winX = parts[0]
            let winY = parts[1]
            let winW = parts[2] - parts[0]
            let winH = parts[3] - parts[1]
            let xRatio: Double = 0.44
            let yRatio: Double
            switch index {
            case 1: yRatio = 0.41
            case 2: yRatio = 0.67
            default: yRatio = 0.41 + Double(min(index - 1, 2)) * 0.24
            }
            let point = CGPoint(x: winX + winW * xRatio, y: winY + winH * yRatio)
            try ScreenInteraction.clickAt(point)
        }
    }

    @discardableResult
    static func executeJS(_ js: String, in browser: String) throws -> String {
        let escapedJS = AppleScriptRunner.escape(js)
        let escapedBrowser = AppleScriptRunner.escape(browser)

        if browser.lowercased().contains("safari") {
            return try AppleScriptRunner.run("""
            tell application "Safari"
                return do JavaScript "\(escapedJS)" in current tab of front window
            end tell
            """)
        }

        return try AppleScriptRunner.run("""
        tell application "\(escapedBrowser)"
            return execute active tab of front window javascript "\(escapedJS)"
        end tell
        """)
    }

    private static func normalizeURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }
}
