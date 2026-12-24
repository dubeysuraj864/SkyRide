import SwiftUI

/// Clean, production-grade first-launch permissions checklist.
struct PermissionsOnboardingView: View {
    @ObservedObject var permissions: PermissionsManager
    var onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                SiriOrbView(phase: permissions.allCoreGranted ? .done : .listening, audioLevel: 0.25, size: 38)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to SkyRide")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text("Enable these macOS permissions so Sky can listen and control your Mac.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            VStack(spacing: 10) {
                permissionRow(
                    icon: "mic.fill",
                    title: "Microphone",
                    subtitle: "Hear your voice commands continuously.",
                    granted: permissions.microphoneGranted,
                    actionTitle: "Allow",
                    action: {
                        Task { await permissions.requestMicrophone() }
                    },
                    settingsAction: { permissions.openPrivacyPane("Privacy_Microphone") }
                )

                permissionRow(
                    icon: "waveform",
                    title: "Speech Recognition",
                    subtitle: "Transcribe your speech into commands.",
                    granted: permissions.speechGranted,
                    actionTitle: "Allow",
                    action: {
                        Task { await permissions.requestSpeech() }
                    },
                    settingsAction: { permissions.openPrivacyPane("Privacy_SpeechRecognition") }
                )

                permissionRow(
                    icon: "macwindow.on.rectangle",
                    title: "Accessibility",
                    subtitle: "Tile windows, move across displays, and click UI elements.",
                    granted: permissions.accessibilityGranted,
                    actionTitle: "Enable",
                    action: {
                        permissions.requestAccessibilityPrompt()
                        permissions.openPrivacyPane("Privacy_Accessibility")
                    },
                    settingsAction: { permissions.openPrivacyPane("Privacy_Accessibility") }
                )

                HStack(spacing: 10) {
                    Image(systemName: "gearshape.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.cyan)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automation (Chrome & System Events)")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("macOS will ask once when Sky first controls an app.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open") {
                        permissions.openPrivacyPane("Privacy_Automation")
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Divider()

            HStack {
                Button("Allow All") {
                    Task { await permissions.requestAllSequentially() }
                }
                .buttonStyle(.bordered)
                .disabled(permissions.allCoreGranted)

                Spacer()

                Button(permissions.allCoreGranted ? "Start SkyRide" : "Continue Anyway") {
                    onContinue()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            permissions.refresh()
            permissions.startPolling()
        }
        .onDisappear {
            permissions.stopPolling()
        }
    }

    private func permissionRow(
        icon: String,
        title: String,
        subtitle: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void,
        settingsAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(granted ? .green : .cyan)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .controlSize(.small)
                Button("Settings", action: settingsAction)
                    .controlSize(.small)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
