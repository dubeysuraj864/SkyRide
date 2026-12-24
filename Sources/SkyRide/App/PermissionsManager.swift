import AppKit
import AVFoundation
import ApplicationServices
import Foundation
import Speech

/// Checks, requests, and deep-links every macOS permission SkyRide needs at launch.
@MainActor
final class PermissionsManager: ObservableObject {
    static let shared = PermissionsManager()

    @Published var microphoneGranted: Bool = false
    @Published var speechGranted: Bool = false
    @Published var accessibilityGranted: Bool = false

    private let onboardingCompletedKey = "skyride.onboarding.completed"
    private var pollTimer: Timer?

    private init() {
        refresh()
    }

    var allCoreGranted: Bool {
        microphoneGranted && speechGranted && accessibilityGranted
    }

    var onboardingCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: onboardingCompletedKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardingCompletedKey) }
    }

    /// Show onboarding ONLY on first launch (never nag repeatedly after user completes/dismisses it).
    var shouldShowOnboardingOnLaunch: Bool {
        !onboardingCompleted && !allCoreGranted
    }

    func markOnboardingCompleted() {
        onboardingCompleted = true
    }

    func refresh() {
        microphoneGranted = (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        speechGranted = (SFSpeechRecognizer.authorizationStatus() == .authorized)
        accessibilityGranted = AXIsProcessTrusted()
    }

    func startPolling() {
        stopPolling()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func requestMicrophone() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        refresh()
    }

    func requestSpeech() async {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { _ in
                continuation.resume()
            }
        }
        refresh()
    }

    func requestAccessibilityPrompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
    }

    func requestAllSequentially() async {
        if !microphoneGranted {
            await requestMicrophone()
        }
        if !speechGranted {
            await requestSpeech()
        }
        if !accessibilityGranted {
            requestAccessibilityPrompt()
        }
        // Trigger harmless Automation check for System Events so macOS prompts once upfront
        Task.detached(priority: .utility) {
            _ = try? AppleScriptRunner.run("tell application \"System Events\" to return name of first process whose frontmost is true", timeout: 4)
        }
        refresh()
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
