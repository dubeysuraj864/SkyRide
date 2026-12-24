import Foundation

/// Fast, offline, deterministic natural-language command parser.
/// Handles single and chained multi-step macOS commands with zero API key required.
enum LocalPlanner {
    static func plan(_ rawInput: String) -> ActionPlan? {
        let cleaned = stripWakeAndPoliteness(rawInput)
        guard !cleaned.isEmpty else { return nil }

        let lower = cleaned.lowercased()

        // 1. Check whole-sentence dual-window / split patterns first (so splitting on "and"/"," doesn't break them)
        if let dualSplit = parseDualWindowSplit(lower) {
            return dualSplit
        }

        // 1a. Check "open one more / another / new browser window at the left/right side"
        if let newWindowSide = parseNewWindowAtSide(lower) {
            return newWindowSide
        }

        // 1a2. Check content-aware window/tab targeting:
        // e.g. "close the window which has YouTube opened", "close youtube tab", "switch to gmail tab"
        if let targetAction = parseWindowOrTabTarget(rawInput, lower: lower) {
            return targetAction
        }

        // 1a3. Check multi-monitor move commands:
        // e.g. "move the window to my external monitor", "send chrome to second screen", "move back to macbook"
        if let displayMove = parseMoveToDisplay(lower) {
            return displayMove
        }

        // 1a4. Check opening the 1st/2nd/3rd video or search result in the browser
        if let resultAction = parseOpenResult(lower) {
            return resultAction
        }

        // 1b. Check positional/profile selection across the whole sentence (e.g. "The chrome profile is opened can you choose middle one")
        if let profileAction = parsePositionalSelection(lower) {
            return profileAction
        }

        // 1c. Quick spoken info (time / date)
        if let quickInfo = parseQuickInfo(lower) {
            return quickInfo
        }

        // 2. Check combined "open <browser> and search <query>" cleanly (only if no further chained task follows)
        if !hasFurtherChainedTask(lower), let openAndSearch = parseOpenAndSearch(cleaned, lower: lower) {
            return openAndSearch
        }

        // 2b. Check combined "open <site> and search <query>" (only if no further chained task follows)
        if !hasFurtherChainedTask(lower), let siteSearch = parseOpenSiteAndSearch(cleaned) {
            return siteSearch
        }

        // 3. Split chained commands ("and then", "then", "and", ",")
        let clauses = splitClauses(cleaned)
        var actions: [SkyAction] = []
        var activeBrowser: String? = detectBrowserMention(lower)
        var activeEngine: String? = nil

        for clause in clauses {
            let trimmed = clause.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let clauseLower = trimmed.lowercased()

            if let b = detectBrowserMention(clauseLower) {
                activeBrowser = b
            }

            if let parsed = parseSingleClause(trimmed, lower: clauseLower, activeBrowser: activeBrowser, defaultEngine: activeEngine) {
                // Remember if this clause opened a searchable site so a following "search X" targets it!
                if let lastEngine = detectSearchEngine(from: clauseLower) {
                    activeEngine = lastEngine
                }
                actions.append(contentsOf: parsed)
            }
        }

        guard !actions.isEmpty else { return nil }

        let reply = buildReply(for: actions)
        return ActionPlan(actions: actions, reply: reply, source: .local)
    }

    // MARK: - Whole-sentence patterns

    /// Matches natural content-based window/tab commands such as:
    /// - "close the window which has YouTube opened"
    /// - "close the chrome window with github"
    /// - "close the youtube tab"
    /// - "switch to the tab with gmail"
    /// - "focus the window showing figma"
    private static func parseWindowOrTabTarget(_ raw: String, lower: String) -> ActionPlan? {
        let isClose = lower.contains("close") || lower.contains("shut") || lower.contains("kill") || lower.contains("exit")
        let isFocus = lower.contains("switch to") || lower.contains("focus") || lower.contains("go to the") || lower.contains("bring up")
        guard isClose || isFocus else { return nil }

        let mentionsWindow = lower.contains("window")
        let mentionsTab = lower.contains("tab")
        guard mentionsWindow || mentionsTab else { return nil }

        // Extract the site/title query using common natural phrasings
        let patterns: [String] = [
            #"(?:window|tab)\s+(?:which|that)\s+(?:has|have|is|contains|shows?)\s+(?:the\s+)?(.+?)(?:\s+opened|\s+open|\s+running|\s+loaded|\s+active)?$"#,
            #"(?:window|tab)\s+(?:with|showing|containing|for|of)\s+(?:the\s+)?(.+?)(?:\s+opened|\s+open|\s+running|\s+loaded|\s+active)?$"#,
            #"(?:close|shut|kill|focus|switch\s+to|go\s+to)\s+(?:the\s+)?(?:chrome\s+|safari\s+|browser\s+)?(.+?)\s+(?:window|tab)$"#
        ]

        var extracted: String?
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
               let range = Range(match.range(at: 1), in: raw) {
                let candidate = String(raw[range])
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "?.!,\"'")))
                    .replacingOccurrences(of: "opened", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "open", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty && candidate.lowercased() != "this" && candidate.lowercased() != "that" && candidate.lowercased() != "chrome" && candidate.lowercased() != "safari" && candidate.lowercased() != "new" && candidate.lowercased() != "active" && candidate.lowercased() != "current" && candidate.lowercased() != "last" && candidate.lowercased() != "next" && candidate.lowercased() != "previous" {
                    extracted = candidate
                    break
                }
            }
        }

        guard let query = extracted else { return nil }
        let browser = detectBrowserMention(lower)

        if isClose {
            if mentionsWindow {
                return ActionPlan(
                    actions: [.closeWindowMatching(query: query, browser: browser)],
                    reply: "Closed the \(query) window.",
                    source: .local,
                    shouldSpeakReply: false
                )
            } else {
                return ActionPlan(
                    actions: [.closeTabMatching(query: query, browser: browser)],
                    reply: "Closed the \(query) tab.",
                    source: .local,
                    shouldSpeakReply: false
                )
            }
        } else {
            return ActionPlan(
                actions: [.focusTabMatching(query: query, browser: browser)],
                reply: "Switched to \(query).",
                source: .local,
                shouldSpeakReply: false
            )
        }
    }

    /// Matches dual/multi-monitor window move commands:
    /// - "move the window to my external monitor"
    /// - "send chrome to external display"
    /// - "move chrome to second screen full screen"
    /// - "move this window back to my macbook"
    /// - "move window to other monitor"
    private static func parseMoveToDisplay(_ lower: String) -> ActionPlan? {
        let mentionsMove =
            lower.contains("move") || lower.contains("send") || lower.contains("put") ||
            lower.contains("shift") || lower.contains("drag") || lower.contains("bring") ||
            lower.contains("push") || lower.contains("throw")

        let mentionsDisplay =
            lower.contains("monitor") || lower.contains("display") ||
            lower.contains("screen") || lower.contains("macbook") || lower.contains("laptop")

        guard mentionsMove && mentionsDisplay else { return nil }

        let target: DisplayTarget
        if lower.contains("external") || lower.contains("second") || lower.contains("2nd") ||
           lower.contains("secondary") || lower.contains("big monitor") || lower.contains("big screen") ||
           lower.contains("outer") || lower.contains("extended") {
            target = .external
        } else if lower.contains("macbook") || lower.contains("laptop") || lower.contains("built-in") ||
                  lower.contains("builtin") || lower.contains("primary") || lower.contains("main monitor") ||
                  lower.contains("main screen") || lower.contains("main display") || lower.contains("first monitor") ||
                  lower.contains("first screen") {
            target = .primary
        } else if lower.contains("other") || lower.contains("next") {
            target = .other
        } else {
            return nil
        }

        let position: WindowPosition?
        if lower.contains("left half") || lower.contains("left side") { position = .leftHalf }
        else if lower.contains("right half") || lower.contains("right side") { position = .rightHalf }
        else if lower.contains("full screen") || lower.contains("fullscreen") || lower.contains("maximize") { position = .full }
        else if lower.contains("center") { position = .center }
        else if lower.contains("top half") { position = .topHalf }
        else if lower.contains("bottom half") { position = .bottomHalf }
        else { position = nil }

        let appName = detectAppMention(lower)
        return ActionPlan(
            actions: [.moveWindowToDisplay(appName: appName, target: target, position: position)],
            reply: "Moved \(appName ?? "window") to \(target.displayName).",
            source: .local,
            shouldSpeakReply: false
        )
    }

    private static func parseOpenResult(_ lower: String) -> ActionPlan? {
        let mentionsTarget = lower.contains("video") || lower.contains("result") || lower.contains("link")
        let mentionsAction = lower.contains("open") || lower.contains("play") || lower.contains("click") || lower.contains("watch") || lower.contains("select")
        guard mentionsTarget && mentionsAction else { return nil }

        let index: Int?
        if lower.contains("first") || lower.contains("1st") || lower.contains("top") { index = 1 }
        else if lower.contains("second") || lower.contains("2nd") { index = 2 }
        else if lower.contains("third") || lower.contains("3rd") { index = 3 }
        else if lower.contains("fourth") || lower.contains("4th") { index = 4 }
        else if lower.contains("fifth") || lower.contains("5th") { index = 5 }
        else { index = nil }

        guard let index else { return nil }
        return ActionPlan(
            actions: [.openResult(index: index, browser: detectBrowserMention(lower))],
            reply: "Opening result #\(index).",
            source: .local,
            shouldSpeakReply: false
        )
    }

    private static func isLikelyAppName(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.split(separator: " ").count <= 3 else { return false }
        let lower = trimmed.lowercased()
        let nonAppTokens = [
            "window", "tab", "which", "that", "has", "with", "opened", "showing",
            "containing", "side", "half", "where", "having", "there", "one more",
            "another", "this", "it", "them", "these", "those", "because", "when", "page"
        ]
        return !nonAppTokens.contains { token in
            lower == token || lower.contains(" \(token) ") || lower.hasPrefix("\(token) ") || lower.hasSuffix(" \(token)")
        }
    }

    private static func parseNewWindowAtSide(_ lower: String) -> ActionPlan? {
        let wantsNewWindow =
            (lower.contains("new") || lower.contains("one more") || lower.contains("another") || lower.contains("second")) &&
            lower.contains("window")

        guard wantsNewWindow else { return nil }

        let position: WindowPosition?
        if lower.contains("top left") { position = .topLeft }
        else if lower.contains("top right") { position = .topRight }
        else if lower.contains("bottom left") { position = .bottomLeft }
        else if lower.contains("bottom right") { position = .bottomRight }
        else if lower.contains("left") { position = .leftHalf }
        else if lower.contains("right") { position = .rightHalf }
        else if lower.contains("top") { position = .topHalf }
        else if lower.contains("bottom") { position = .bottomHalf }
        else if lower.contains("full") || lower.contains("maximize") { position = .full }
        else if lower.contains("center") { position = .center }
        else { position = nil }

        let browser = detectBrowserMention(lower) ?? "Google Chrome"

        if let position {
            return ActionPlan(
                actions: [
                    .browserTab(command: .newWindow, browser: browser),
                    .tileWindow(appName: browser, position: position, windowIndex: 1)
                ],
                reply: "Opened a new \(browser) window on the \(position.displayName).",
                source: .local,
                shouldSpeakReply: false
            )
        }

        return ActionPlan(
            actions: [.browserTab(command: .newWindow, browser: browser)],
            reply: "Opened a new \(browser) window.",
            source: .local,
            shouldSpeakReply: false
        )
    }

    private static func parseQuickInfo(_ lower: String) -> ActionPlan? {
        if lower.contains("what time") || lower == "time" || lower.contains("current time") {
            let fmt = DateFormatter()
            fmt.timeStyle = .short
            let timeStr = fmt.string(from: Date())
            return ActionPlan(actions: [], reply: "It's \(timeStr).", source: .local, shouldSpeakReply: true)
        }
        if lower.contains("what date") || lower.contains("what's the date") || lower.contains("today's date") || lower == "date" {
            let fmt = DateFormatter()
            fmt.dateStyle = .long
            let dateStr = fmt.string(from: Date())
            return ActionPlan(actions: [], reply: "Today is \(dateStr).", source: .local, shouldSpeakReply: true)
        }
        return nil
    }

    private static func parsePositionalSelection(_ lower: String) -> ActionPlan? {
        let hasSelectionVerb =
            lower.contains("choose") || lower.contains("select") || lower.contains("pick") ||
            lower.contains("click") || lower.contains("open the") || lower.contains("use the") ||
            lower.contains("guest mode") || lower.contains("add profile")

        let hasContext =
            lower.contains("profile") || lower.contains("middle") || lower.contains("second") ||
            lower.contains("first") || lower.contains("third") || lower.contains("guest mode") ||
            lower.contains("add profile") || lower.contains("one")

        guard hasSelectionVerb && hasContext else { return nil }

        let ordinal: ScreenInteraction.Ordinal?
        if lower.contains("guest mode") || lower.contains("guest") {
            ordinal = .guest
        } else if lower.contains("add profile") || lower.contains("add new") {
            ordinal = .add
        } else if lower.contains("middle") || lower.contains("center") || lower.contains("second") || lower.contains("2nd") {
            ordinal = .middle
        } else if lower.contains("first") || lower.contains("1st") || (lower.contains("left") && !lower.contains("half")) {
            ordinal = .first
        } else if lower.contains("third") || lower.contains("3rd") {
            ordinal = .third
        } else if lower.contains("fourth") || lower.contains("4th") || lower.contains("last") {
            ordinal = .last
        } else if lower.contains("right") && !lower.contains("half") {
            ordinal = .right
        } else {
            ordinal = nil
        }

        guard let ordinal else { return nil }

        let appHint = detectAppMention(lower) ?? "Google Chrome"
        return ActionPlan(
            actions: [.selectUIItem(ordinal: ordinal, appHint: appHint)],
            reply: "Selected the \(ordinal.rawValue) option.",
            source: .local,
            shouldSpeakReply: false
        )
    }

    private static func parseDualWindowSplit(_ lower: String) -> ActionPlan? {
        // e.g. "make browser window one at half left, one at right half, like a two window"
        // or "two chrome windows side by side"
        // or "split chrome windows"
        let mentionsTwoWindows =
            (lower.contains("two window") || lower.contains("2 window") ||
             lower.contains("side by side") || lower.contains("split screen") ||
             lower.contains("split window") ||
             (lower.contains("left") && lower.contains("right") && (lower.contains("one") || lower.contains("browser") || lower.contains("chrome") || lower.contains("safari"))))

        if mentionsTwoWindows {
            // Check if user named two distinct apps: e.g. "put chrome on the left and code on the right"
            if let pair = extractTwoApps(from: lower) {
                let left = SystemController.resolveCanonicalAppName(pair.0)
                let right = SystemController.resolveCanonicalAppName(pair.1)
                return ActionPlan(
                    actions: [.splitApps(leftApp: left, rightApp: right)],
                    reply: "Done. \(left) is on the left and \(right) is on the right.",
                    source: .local
                )
            }

            let browser = detectBrowserMention(lower) ?? "Google Chrome"
            return ActionPlan(
                actions: [.splitBrowserWindows(browser: browser, leftURL: nil, rightURL: nil)],
                reply: "Done. Two \(browser) windows are now side by side.",
                source: .local
            )
        }

        return nil
    }

    private static func extractTwoApps(from lower: String) -> (String, String)? {
        let knownApps = ["chrome", "safari", "code", "vs code", "vscode", "cursor", "xcode", "terminal", "finder", "notes", "slack", "figma", "music", "spotify", "settings"]
        var found: [(app: String, pos: String.Index)] = []
        for app in knownApps {
            if let range = lower.range(of: "\\b\(NSRegularExpression.escapedPattern(for: app))\\b", options: .regularExpression) {
                // Skip duplicate aliases (e.g. "code" inside "vs code")
                let overlaps = found.contains { existing in
                    lower.distance(from: existing.pos, to: range.lowerBound) == 0 ||
                    (existing.app == "vs code" && app == "code") ||
                    (existing.app == "vscode" && app == "code")
                }
                if !overlaps {
                    found.append((app, range.lowerBound))
                }
            }
        }
        let sorted = found.sorted { $0.pos < $1.pos }
        guard sorted.count >= 2 else { return nil }
        return (sorted[0].app, sorted[1].app)
    }

    /// Returns true if a sentence contains a chained follow-up task after an initial "open X and search Y".
    private static func hasFurtherChainedTask(_ lower: String) -> Bool {
        let chainMarkers = [
            " and then ", " then open ", " then close ", " then play ", " then move ", " then put ", " then tile ",
            " and open ", " and close ", " and play ", " and move ", " and put ", " and tile ", " and set ",
            ", then ", ", open ", ", close ", ", play ", ", move ", ", put "
        ]
        // Count how many distinct action verbs appear after the start
        var hits = 0
        for marker in chainMarkers where lower.contains(marker) {
            hits += 1
        }
        return hits >= 1
    }

    private static func parseOpenSiteAndSearch(_ raw: String) -> ActionPlan? {
        let pattern = #"^(?:open|go to|visit|launch|navigate to|pull up|bring up)\s+(?:the\s+)?(youtube|you tube|github|git hub|reddit|stackoverflow|stack overflow|amazon|wikipedia|wiki|google maps|maps|twitter|x|linkedin|duckduckgo|google)\s+(?:and(?:\s+then)?|then|,)\s+(?:search(?:\s+for)?|find|look up|play)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let siteRange = Range(match.range(at: 1), in: raw),
              let queryRange = Range(match.range(at: 2), in: raw) else {
            return nil
        }

        let site = String(raw[siteRange]).lowercased()
        let query = String(raw[queryRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let engine = detectSearchEngine(from: site) else { return nil }

        return ActionPlan(
            actions: [.searchWeb(query: query, engine: engine, browser: nil)],
            reply: "Searching \(engine.capitalized) for \(query).",
            source: .local,
            shouldSpeakReply: false
        )
    }

    private static func detectSearchEngine(from lower: String) -> String? {
        if lower.contains("youtube") || lower.contains("you tube") { return "youtube" }
        if lower.contains("github") || lower.contains("git hub") { return "github" }
        if lower.contains("reddit") { return "reddit" }
        if lower.contains("stackoverflow") || lower.contains("stack overflow") { return "stackoverflow" }
        if lower.contains("amazon") { return "amazon" }
        if lower.contains("wikipedia") || lower.contains("wiki") { return "wikipedia" }
        if lower.contains("maps") { return "maps" }
        if lower.contains("twitter") || lower == "x" { return "twitter" }
        if lower.contains("linkedin") { return "linkedin" }
        if lower.contains("duckduckgo") || lower.contains("ddg") { return "duckduckgo" }
        if lower.contains("google") { return "google" }
        return nil
    }

    private static func parseOpenAndSearch(_ raw: String, lower: String) -> ActionPlan? {
        let pattern = #"^(?:open|launch|go to)\s+(?:my\s+)?(google chrome|chrome|safari|browser)\s+(?:and|then)\s+(?:search(?:\s+for)?|google|look up)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let browserRange = Range(match.range(at: 1), in: raw),
              let queryRange = Range(match.range(at: 2), in: raw) else {
            return nil
        }

        let browser = SystemController.resolveCanonicalAppName(String(raw[browserRange]))
        var query = String(raw[queryRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        var engine = "google"

        if query.lowercased().hasSuffix(" on youtube") {
            engine = "youtube"
            query = String(query.dropLast(" on youtube".count)).trimmingCharacters(in: .whitespaces)
        } else if query.lowercased().hasSuffix(" on github") {
            engine = "github"
            query = String(query.dropLast(" on github".count)).trimmingCharacters(in: .whitespaces)
        }

        return ActionPlan(
            actions: [.searchWeb(query: query, engine: engine, browser: browser)],
            reply: "Searching \(engine.capitalized) for \(query) in \(browser).",
            source: .local
        )
    }

    // MARK: - Single Clause Parsing

    private static func parseSingleClause(_ raw: String, lower: String, activeBrowser: String?, defaultEngine: String? = nil) -> [SkyAction]? {
        // Window positioning (single window)
        if let tile = parseTileAction(lower, activeBrowser: activeBrowser) {
            return [tile]
        }

        // Close / quit app FIRST for explicit close/quit commands (so "close system settings" doesn't OPEN settings!)
        if let closePrefix = ["close ", "quit ", "exit ", "shut down ", "kill "].first(where: { lower.hasPrefix($0) }) {
            let app = cleanAppName(String(raw.dropFirst(closePrefix.count)))
            if isLikelyAppName(app) {
                return [.closeApp(name: SystemController.resolveCanonicalAppName(app))]
            }
        }

        // System Settings panes (only when NOT closing/quitting settings!)
        if (lower.contains("settings") || lower.contains("preferences")) && !lower.contains("close") && !lower.contains("quit") && !lower.contains("exit") {
            let pane = extractSettingsPane(from: lower)
            return [.openSettingsPane(pane: pane)]
        }

        // Music & media
        if let media = parseMediaAction(raw, lower: lower) {
            return [media]
        }

        // System controls (volume, dark mode, screenshot, lock, desktop)
        if let sys = parseSystemControl(lower) {
            return [sys]
        }

        // Common keyboard shortcuts (copy, paste, undo, redo, save, select all, enter, esc, incognito, devtools)
        if let shortcut = parseShortcutAction(lower) {
            return [shortcut]
        }

        // Quick Finder folders (downloads, desktop, documents, home, applications)
        if let folder = parseFolderAction(lower) {
            return [folder]
        }

        // Browser tabs
        if let tab = parseBrowserTab(lower, activeBrowser: activeBrowser) {
            return [tab]
        }

        // Browser navigation (back, forward, reload, scroll, zoom)
        if let nav = parseBrowserNavigation(raw, lower: lower, activeBrowser: activeBrowser) {
            return [nav]
        }

        // In-page click / find / type
        if let page = parseInPageAction(raw, lower: lower, activeBrowser: activeBrowser) {
            return [page]
        }

        // Web search
        if let search = parseSearchAction(raw, lower: lower, activeBrowser: activeBrowser, defaultEngine: defaultEngine) {
            return [search]
        }

        // Open URL directly
        if let urlAction = parseOpenURL(raw, lower: lower, activeBrowser: activeBrowser) {
            return [urlAction]
        }

        // Open app (strictly reject full natural-language sentences)
        if let openPrefix = ["open up ", "open ", "launch ", "start ", "switch to ", "bring up ", "pull up ", "focus ", "show me ", "show "].first(where: { lower.hasPrefix($0) }) {
            let app = cleanAppName(String(raw.dropFirst(openPrefix.count)))
            if isLikelyAppName(app) {
                return [.openApp(name: SystemController.resolveCanonicalAppName(app))]
            }
        }

        return nil
    }

    private static func parseShortcutAction(_ lower: String) -> SkyAction? {
        switch lower {
        case "copy", "copy that", "copy this": return .keyShortcut(keys: "cmd+c")
        case "paste", "paste it", "paste here": return .keyShortcut(keys: "cmd+v")
        case "cut", "cut that": return .keyShortcut(keys: "cmd+x")
        case "undo", "undo that": return .keyShortcut(keys: "cmd+z")
        case "redo", "redo that": return .keyShortcut(keys: "cmd+shift+z")
        case "save", "save file", "save this": return .keyShortcut(keys: "cmd+s")
        case "select all": return .keyShortcut(keys: "cmd+a")
        case "press enter", "hit enter", "enter", "press return": return .keyShortcut(keys: "enter")
        case "press escape", "escape", "press esc", "esc": return .keyShortcut(keys: "escape")
        case "press tab": return .keyShortcut(keys: "tab")
        case "press space", "space": return .keyShortcut(keys: "space")
        case "incognito", "incognito window", "private window", "open incognito", "new incognito window":
            return .keyShortcut(keys: "cmd+shift+n")
        case "dev tools", "devtools", "open dev tools", "inspect", "inspect element":
            return .keyShortcut(keys: "cmd+opt+i")
        case "downloads history", "open downloads page", "browser downloads":
            return .keyShortcut(keys: "cmd+shift+j")
        case "history", "open history", "browser history":
            return .keyShortcut(keys: "cmd+y")
        case "bookmarks", "show bookmarks", "toggle bookmarks":
            return .keyShortcut(keys: "cmd+shift+b")
        case "spotlight":
            return .keyShortcut(keys: "cmd+space")
        default:
            return nil
        }
    }

    private static func parseFolderAction(_ lower: String) -> SkyAction? {
        let map: [String: String] = [
            "downloads": "~/Downloads",
            "downloads folder": "~/Downloads",
            "desktop folder": "~/Desktop",
            "documents": "~/Documents",
            "documents folder": "~/Documents",
            "home folder": "~",
            "applications folder": "/Applications"
        ]
        for prefix in ["open ", "show ", "go to "] where lower.hasPrefix(prefix) {
            let target = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let path = map[target] {
                return .shellCommand(command: "open \(path)")
            }
        }
        return nil
    }

    private static func parseTileAction(_ lower: String, activeBrowser: String?) -> SkyAction? {
        let position: WindowPosition?
        if lower.contains("top left") { position = .topLeft }
        else if lower.contains("top right") { position = .topRight }
        else if lower.contains("bottom left") { position = .bottomLeft }
        else if lower.contains("bottom right") { position = .bottomRight }
        else if lower.contains("left half") || lower.contains("half left") || lower.contains("snap left") || lower.contains("to the left") || lower.contains("on the left") || lower.contains("at the left") || lower.contains("left side") {
            position = .leftHalf
        } else if lower.contains("right half") || lower.contains("half right") || lower.contains("snap right") || lower.contains("to the right") || lower.contains("on the right") || lower.contains("at the right") || lower.contains("right side") {
            position = .rightHalf
        } else if lower.contains("top half") || lower.contains("upper half") || lower.contains("top side") { position = .topHalf }
        else if lower.contains("bottom half") || lower.contains("lower half") || lower.contains("bottom side") { position = .bottomHalf }
        else if lower.contains("maximize") || lower.contains("full screen") || lower.contains("fullscreen") || lower.contains("fill screen") {
            position = .full
        } else if lower.contains("center window") || lower.contains("center the window") {
            position = .center
        } else {
            position = nil
        }

        guard let position else { return nil }

        var windowIndex: Int? = nil
        if lower.contains("window 2") || lower.contains("second window") || lower.contains("other window") {
            windowIndex = 2
        } else if lower.contains("window 1") || lower.contains("first window") {
            windowIndex = 1
        }

        let appName = detectAppMention(lower) ?? activeBrowser
        return .tileWindow(appName: appName, position: position, windowIndex: windowIndex)
    }

    private static func parseMediaAction(_ raw: String, lower: String) -> SkyAction? {
        if lower == "pause" || lower == "pause music" || lower == "stop music" {
            return .mediaControl(command: .pause, query: nil)
        }
        if lower == "resume" || lower == "resume music" || lower == "play music" || lower == "play" {
            return .mediaControl(command: .play, query: nil)
        }
        if lower.contains("next song") || lower.contains("next track") || lower == "skip" || lower == "skip song" {
            return .mediaControl(command: .next, query: nil)
        }
        if lower.contains("previous song") || lower.contains("previous track") || lower == "last song" {
            return .mediaControl(command: .previous, query: nil)
        }
        if lower.hasPrefix("play ") {
            let query = String(raw.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty && query.lowercased() != "music" {
                return .mediaControl(command: .searchAndPlay, query: query)
            }
            return .mediaControl(command: .play, query: nil)
        }
        return nil
    }

    private static func parseSystemControl(_ lower: String) -> SkyAction? {
        if lower.contains("set volume") || lower.contains("volume to ") {
            let digits = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if let num = Int(digits) {
                return .systemControl(command: .setVolume, value: num)
            }
        }
        if lower.contains("volume up") || lower.contains("turn up volume") || lower.contains("louder") || lower.contains("increase volume") {
            return .systemControl(command: .volumeUp, value: nil)
        }
        if lower.contains("volume down") || lower.contains("turn down volume") || lower.contains("quieter") || lower.contains("lower volume") || lower.contains("decrease volume") {
            return .systemControl(command: .volumeDown, value: nil)
        }
        if lower.contains("unmute") {
            return .systemControl(command: .unmute, value: nil)
        }
        if lower.contains("mute") {
            return .systemControl(command: .mute, value: nil)
        }
        if lower.contains("dark mode on") || lower.contains("enable dark mode") || lower.contains("turn on dark mode") {
            return .systemControl(command: .darkModeOn, value: nil)
        }
        if lower.contains("dark mode off") || lower.contains("disable dark mode") || lower.contains("turn off dark mode") || lower.contains("light mode") {
            return .systemControl(command: .darkModeOff, value: nil)
        }
        if lower.contains("dark mode") {
            return .systemControl(command: .darkModeToggle, value: nil)
        }
        if lower.contains("screenshot selection") || lower.contains("capture selection") {
            return .systemControl(command: .screenshotSelection, value: nil)
        }
        if lower.contains("screenshot") || lower.contains("screen shot") {
            return .systemControl(command: .screenshot, value: nil)
        }
        if lower.contains("lock screen") || lower.contains("lock my mac") || lower.contains("lock computer") {
            return .systemControl(command: .lockScreen, value: nil)
        }
        if lower.contains("sleep display") || lower.contains("turn off screen") {
            return .systemControl(command: .sleepDisplay, value: nil)
        }
        if lower.contains("show desktop") {
            return .systemControl(command: .showDesktop, value: nil)
        }
        if lower.contains("mission control") {
            return .systemControl(command: .missionControl, value: nil)
        }
        if lower.contains("minimize") {
            return .systemControl(command: .minimizeWindow, value: nil)
        }
        return nil
    }

    private static func parseBrowserTab(_ lower: String, activeBrowser: String?) -> SkyAction? {
        if lower.contains("new tab") || lower.contains("open tab") || lower.contains("one more tab") || lower.contains("another tab") {
            return .browserTab(command: .newTab, browser: activeBrowser)
        }
        if lower.contains("close tab") || lower.contains("close this tab") {
            return .browserTab(command: .closeTab, browser: activeBrowser)
        }
        if lower.contains("next tab") || lower.contains("switch tab") {
            return .browserTab(command: .nextTab, browser: activeBrowser)
        }
        if lower.contains("previous tab") || lower.contains("prev tab") || lower.contains("last tab") {
            return .browserTab(command: .previousTab, browser: activeBrowser)
        }
        if lower.contains("reopen tab") || lower.contains("undo close tab") {
            return .browserTab(command: .reopenTab, browser: activeBrowser)
        }
        if lower.contains("duplicate tab") {
            return .browserTab(command: .duplicateTab, browser: activeBrowser)
        }
        if lower.contains("new window") || lower.contains("new browser window") || lower.contains("one more window") || lower.contains("another window") || (lower.contains("one more") && lower.contains("window")) {
            return .browserTab(command: .newWindow, browser: activeBrowser)
        }
        return nil
    }

    private static func parseBrowserNavigation(_ raw: String, lower: String, activeBrowser: String?) -> SkyAction? {
        if lower == "back" || lower == "go back" || lower.contains("navigate back") {
            return .browserNavigate(command: .back, browser: activeBrowser)
        }
        if lower == "forward" || lower == "go forward" || lower.contains("navigate forward") {
            return .browserNavigate(command: .forward, browser: activeBrowser)
        }
        if lower == "reload" || lower == "refresh" || lower.contains("reload page") || lower.contains("refresh page") {
            return .browserNavigate(command: .reload, browser: activeBrowser)
        }
        if lower.contains("address bar") || lower.contains("url bar") {
            return .browserNavigate(command: .focusAddressBar, browser: activeBrowser)
        }
        if lower.contains("zoom in") {
            return .browserNavigate(command: .zoomIn, browser: activeBrowser)
        }
        if lower.contains("zoom out") {
            return .browserNavigate(command: .zoomOut, browser: activeBrowser)
        }
        if lower.contains("reset zoom") {
            return .browserNavigate(command: .zoomReset, browser: activeBrowser)
        }
        if lower.contains("scroll down") || lower == "page down" {
            return .browserScroll(direction: .down, amount: 520, browser: activeBrowser)
        }
        if lower.contains("scroll up") || lower == "page up" {
            return .browserScroll(direction: .up, amount: 520, browser: activeBrowser)
        }
        if lower.contains("scroll to top") || lower.contains("go to top") {
            return .browserScroll(direction: .top, amount: 0, browser: activeBrowser)
        }
        if lower.contains("scroll to bottom") || lower.contains("go to bottom") {
            return .browserScroll(direction: .bottom, amount: 0, browser: activeBrowser)
        }
        return nil
    }

    private static func parseInPageAction(_ raw: String, lower: String, activeBrowser: String?) -> SkyAction? {
        if lower.hasPrefix("click ") {
            let target = String(raw.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty {
                return .browserClick(target: target, browser: activeBrowser)
            }
        }
        if lower.hasPrefix("find ") {
            let query = String(raw.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                return .browserFind(query: query, browser: activeBrowser)
            }
        }
        if lower.hasPrefix("type ") {
            let text = String(raw.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                return .typeText(text: text)
            }
        }
        return nil
    }

    private static func parseSearchAction(_ raw: String, lower: String, activeBrowser: String?, defaultEngine: String? = nil) -> SkyAction? {
        let prefixes = ["search youtube for ", "search github for ", "search reddit for ", "search amazon for ", "search wikipedia for ", "search google for ", "search for ", "search ", "google ", "look up "]
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                var query = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                var engine = defaultEngine ?? "google"
                if prefix.contains("youtube") { engine = "youtube" }
                else if prefix.contains("github") { engine = "github" }
                else if prefix.contains("reddit") { engine = "reddit" }
                else if prefix.contains("amazon") { engine = "amazon" }
                else if prefix.contains("wikipedia") { engine = "wikipedia" }
                else if prefix.contains("google") { engine = "google" }
                else if let suffixEngine = detectSuffixEngine(in: &query) {
                    engine = suffixEngine
                }
                if !query.isEmpty {
                    return .searchWeb(query: query, engine: engine, browser: activeBrowser)
                }
            }
        }
        return nil
    }

    private static func detectSuffixEngine(in query: inout String) -> String? {
        let lower = query.lowercased()
        let suffixes: [(String, String)] = [
            (" on youtube", "youtube"),
            (" on github", "github"),
            (" on reddit", "reddit"),
            (" on amazon", "amazon"),
            (" on wikipedia", "wikipedia"),
            (" on google", "google"),
            (" on maps", "maps"),
            (" on stack overflow", "stackoverflow"),
            (" on stackoverflow", "stackoverflow"),
            (" on twitter", "twitter"),
            (" on x", "twitter"),
            (" on linkedin", "linkedin")
        ]
        for (suffix, engine) in suffixes where lower.hasSuffix(suffix) {
            query = String(query.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return engine
        }
        return nil
    }

    private static func parseOpenURL(_ raw: String, lower: String, activeBrowser: String?) -> SkyAction? {
        let prefixes = ["open ", "go to ", "navigate to ", "visit "]
        for prefix in prefixes where lower.hasPrefix(prefix) {
            let target = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if target.contains(".") && !target.contains(" ") {
                return .openURL(url: target, browser: activeBrowser)
            }
            let shortcuts: [String: String] = [
                "youtube": "https://www.youtube.com",
                "you tube": "https://www.youtube.com",
                "github": "https://github.com",
                "git hub": "https://github.com",
                "gmail": "https://mail.google.com",
                "mail": "https://mail.google.com",
                "reddit": "https://www.reddit.com",
                "twitter": "https://x.com",
                "x": "https://x.com",
                "linkedin": "https://www.linkedin.com",
                "instagram": "https://www.instagram.com",
                "google": "https://www.google.com",
                "google maps": "https://maps.google.com",
                "google drive": "https://drive.google.com",
                "google docs": "https://docs.google.com",
                "google sheets": "https://sheets.google.com",
                "google calendar": "https://calendar.google.com",
                "chatgpt": "https://chatgpt.com",
                "chat gpt": "https://chatgpt.com",
                "claude": "https://claude.ai",
                "gemini": "https://gemini.google.com",
                "netflix": "https://www.netflix.com",
                "notion": "https://www.notion.so",
                "linear": "https://linear.app",
                "vercel": "https://vercel.com",
                "figma": "https://www.figma.com",
                "stackoverflow": "https://stackoverflow.com",
                "stack overflow": "https://stackoverflow.com",
                "amazon": "https://www.amazon.com"
            ]
            if let mapped = shortcuts[target.lowercased()] {
                return .openURL(url: mapped, browser: activeBrowser)
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func stripWakeAndPoliteness(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let leading = [
            "hey sky,", "hey sky", "hi sky,", "hi sky", "ok sky,", "ok sky", "okay sky,", "okay sky",
            "sky,", "sky",
            "can you please", "could you please", "would you please", "will you please",
            "can you just", "could you just", "would you just", "will you just",
            "can you", "could you", "would you", "will you",
            "i said", "i told you to", "i told you", "i asked you to", "i asked", "i meant",
            "go ahead and", "i want you to", "i need you to", "i would like you to",
            "please", "just", "quickly", "actually", "kindly", "maybe", "simply", "now", "okay", "ok", "um", "uh"
        ]
        let trailing = [
            "right now", "for me", "please", "thanks", "thank you", "now"
        ]

        var changed = true
        while changed {
            changed = false
            let lower = s.lowercased()
            for p in leading {
                if lower.hasPrefix(p) {
                    let nextCharIndex = s.index(s.startIndex, offsetBy: p.count)
                    // Require word boundary after prefix so "nowhere" or "opening" isn't clipped
                    if nextCharIndex == s.endIndex || !s[nextCharIndex].isLetter {
                        s = String(s[nextCharIndex...]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
                        changed = true
                        break
                    }
                }
            }
            if !changed {
                for t in trailing {
                    if lower.hasSuffix(t) {
                        let cutIndex = s.index(s.endIndex, offsetBy: -t.count)
                        if cutIndex == s.startIndex || !s[s.index(before: cutIndex)].isLetter {
                            s = String(s[..<cutIndex]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
                            changed = true
                            break
                        }
                    }
                }
            }
        }
        while s.hasSuffix("?") || s.hasSuffix(".") {
            s.removeLast()
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitClauses(_ input: String) -> [String] {
        let normalized = input
            .replacingOccurrences(of: " and then ", with: " | ", options: .caseInsensitive)
            .replacingOccurrences(of: " then ", with: " | ", options: .caseInsensitive)
            .replacingOccurrences(of: " and ", with: " | ", options: .caseInsensitive)
            .replacingOccurrences(of: ",", with: " | ")
        return normalized.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func cleanAppName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let dropLeading = ["my ", "the ", "app "]
        for p in dropLeading where s.lowercased().hasPrefix(p) {
            s = String(s.dropFirst(p.count))
        }
        if s.lowercased().hasSuffix(" app") {
            s = String(s.dropLast(4))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func detectBrowserMention(_ lower: String) -> String? {
        if lower.contains("safari") { return "Safari" }
        if lower.contains("chrome") || lower.contains("browser") { return "Google Chrome" }
        return nil
    }

    private static func detectAppMention(_ lower: String) -> String? {
        let aliases = ["google chrome", "chrome", "safari", "visual studio code", "vs code", "vscode", "code", "cursor", "xcode", "terminal", "finder", "notes", "slack", "figma", "music", "spotify", "system settings", "settings"]
        for alias in aliases {
            if lower.contains(alias) {
                return SystemController.resolveCanonicalAppName(alias)
            }
        }
        return nil
    }

    private static func extractSettingsPane(from lower: String) -> String? {
        let panes = ["wifi", "wi-fi", "network", "bluetooth", "sound", "audio", "display", "brightness", "battery", "appearance", "wallpaper", "privacy", "security", "accessibility", "keyboard", "trackpad", "notifications", "general", "storage", "dock"]
        return panes.first { lower.contains($0) }
    }

    private static func buildReply(for actions: [SkyAction]) -> String {
        if actions.count == 1 {
            return "Done. \(actions[0].summary)."
        }
        return "Done. Completed \(actions.count) actions."
    }
}
