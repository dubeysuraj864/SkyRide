import Foundation

/// Runs a sequence of SkyActions off the main thread and reports step progress.
final class AutomationEngine {
    func execute(
        _ actions: [SkyAction],
        onUpdate: @escaping @MainActor (Int, ExecutionStep.StepStatus, String?) -> Void
    ) async {
        for (index, action) in actions.enumerated() {
            await onUpdate(index, .running, nil)
            do {
                let detail = try await Task.detached(priority: .userInitiated) {
                    try Self.perform(action)
                }.value
                await onUpdate(index, .success, detail)
                // Tiny pacing between chained actions so apps/windows settle smoothly
                if index < actions.count - 1 {
                    try? await Task.sleep(nanoseconds: 260_000_000)
                }
            } catch {
                await onUpdate(index, .failed, error.localizedDescription)
            }
        }
    }

    private static func perform(_ action: SkyAction) throws -> String? {
        switch action {
        case .openApp(let name):
            try SystemController.openApp(named: name)
            return nil
        case .closeApp(let name):
            try SystemController.closeApp(named: name)
            return nil
        case .openURL(let url, let browser):
            try BrowserController.openURL(url, browser: browser)
            return nil
        case .searchWeb(let query, let engine, let browser):
            try BrowserController.search(query: query, engine: engine, browser: browser)
            return nil
        case .openSettingsPane(let pane):
            try SystemController.openSettings(pane: pane)
            return nil
        case .browserTab(let command, let browser):
            try BrowserController.tabCommand(command, browser: browser)
            return nil
        case .browserNavigate(let command, let browser):
            try BrowserController.navigate(command, browser: browser)
            return nil
        case .browserScroll(let direction, let amount, let browser):
            try BrowserController.scroll(direction: direction, amount: amount, browser: browser)
            return nil
        case .browserClick(let target, let browser):
            try BrowserController.clickElement(matching: target, browser: browser)
            return nil
        case .browserType(let text, let submit, let browser):
            try BrowserController.typeIntoFocused(text: text, submit: submit, browser: browser)
            return nil
        case .browserFind(let query, let browser):
            try BrowserController.findInPage(query: query, browser: browser)
            return nil
        case .closeWindowMatching(let query, let browser):
            try BrowserController.closeWindowMatching(query: query, browser: browser)
            return nil
        case .closeTabMatching(let query, let browser):
            try BrowserController.closeTabMatching(query: query, browser: browser)
            return nil
        case .focusTabMatching(let query, let browser):
            try BrowserController.focusTabMatching(query: query, browser: browser)
            return nil
        case .openResult(let index, let browser):
            try BrowserController.openResult(index: index, browser: browser)
            return nil
        case .tileWindow(let appName, let position, let windowIndex):
            try WindowManager.tile(appName: appName, position: position, windowIndex: windowIndex)
            return nil
        case .splitBrowserWindows(let browser, let leftURL, let rightURL):
            let resolved = BrowserController.resolvedBrowser(browser)
            try WindowManager.splitBrowserWindows(browser: resolved, leftURL: leftURL, rightURL: rightURL)
            return nil
        case .splitApps(let leftApp, let rightApp):
            try WindowManager.splitTwoApps(leftApp: leftApp, rightApp: rightApp)
            return nil
        case .moveWindowToDisplay(let appName, let target, let position):
            try WindowManager.moveToDisplay(appName: appName, target: target, position: position)
            return nil
        case .mediaControl(let command, let query):
            try SystemController.mediaControl(command, query: query)
            return nil
        case .systemControl(let command, let value):
            try SystemController.systemControl(command, value: value)
            return nil
        case .keyShortcut(let keys):
            try SystemController.sendKeyShortcut(keys)
            return nil
        case .typeText(let text):
            try SystemController.typeText(text)
            return nil
        case .selectUIItem(let ordinal, let appHint):
            try ScreenInteraction.selectProfileOrItem(ordinal, appHint: appHint)
            return nil
        case .shellCommand(let command):
            guard Self.isSafeShellCommand(command) else {
                throw AppleScriptError.executionFailed("Blocked potentially destructive command for safety.")
            }
            let out = try SystemController.runShell(command)
            return out.isEmpty ? nil : String(out.prefix(120))
        case .speak:
            return nil
        }
    }

    private static func isSafeShellCommand(_ cmd: String) -> Bool {
        let lower = cmd.lowercased()
        let blocked = [
            "rm -rf /", "rm -fr /", "rm -rf ~", "mkfs", "dd if=",
            "diskutil erase", "shutdown", "reboot", "sudo rm", ":(){:|:&};:"
        ]
        return !blocked.contains { lower.contains($0) }
    }
}
