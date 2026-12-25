import AppKit
import SwiftUI

@main
struct SkyRideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Settings {
            SettingsView(
                settings: delegate.state.settings,
                voiceEngine: delegate.state.voiceEngine,
                onContinuousChanged: { delegate.state.setContinuousMode($0) }
            )
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private let permissions = PermissionsManager.shared
    private var statusItem: NSStatusItem?
    private var panel: FloatingPanel?
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var hotkey: GlobalHotkey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: prevent duplicate orbs & mic contention
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        setupMenuBarItem()
        setupFloatingPanel()

        // Global Option + Space toggles continuous listening
        hotkey = GlobalHotkey { [weak self] in
            self?.state.toggleContinuousListening()
        }

        // Show the compact top-left revolving Siri orb immediately
        panel?.orderFrontRegardless()

        // Check & prompt all required macOS permissions at startup if any are missing
        permissions.refresh()
        if permissions.shouldShowOnboardingOnLaunch {
            showOnboardingWindow()
        } else {
            state.startIfEnabled()
        }
    }

    private func showOnboardingWindow() {
        if let onboardingWindow {
            onboardingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = PermissionsOnboardingView(permissions: permissions) { [weak self] in
            guard let self else { return }
            self.permissions.markOnboardingCompleted()
            self.onboardingWindow?.close()
            self.onboardingWindow = nil
            self.state.startIfEnabled()
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "SkyRide Permissions"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.onboardingWindow = window
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "waveform.circle.fill", accessibilityDescription: "SkyRide")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Listening (⌥Space)", action: #selector(menuToggleListen), keyEquivalent: "")
        menu.addItem(withTitle: "Type Command…", action: #selector(menuTypeCommand), keyEquivalent: "k")
        menu.addItem(withTitle: "Permissions…", action: #selector(menuPermissions), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SkyRide", action: #selector(menuQuit), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func setupFloatingPanel() {
        let hostingView = NSHostingView(rootView: OverlayView(state: state, settings: state.settings))
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 404, height: 82))
        panel.contentView = hostingView
        panel.onEscape = { [weak self] in
            self?.state.closeTypeBar()
        }
        panel.restorePositionOrTopLeft()
        self.panel = panel
    }

    @objc private func menuToggleListen() {
        panel?.orderFrontRegardless()
        state.toggleContinuousListening()
    }

    @objc private func menuTypeCommand() {
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        state.openTypeBar()
    }

    @objc private func menuPermissions() {
        showOnboardingWindow()
    }

    private func showSettingsWindow() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsView(
            settings: state.settings,
            voiceEngine: state.voiceEngine,
            onContinuousChanged: { [weak self] enabled in
                self?.state.setContinuousMode(enabled)
            },
            onClose: { [weak self] in
                self?.settingsWindow?.close()
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "SkyRide Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    @objc private func menuSettings() {
        showSettingsWindow()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
