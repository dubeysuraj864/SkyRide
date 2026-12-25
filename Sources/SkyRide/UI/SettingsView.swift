import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: SkySettings
    @ObservedObject var voiceEngine: VoiceEngine
    @Environment(\.dismiss) private var dismiss
    var onContinuousChanged: (Bool) -> Void
    var onClose: (() -> Void)? = nil

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("SkyRide Settings")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Button("Done") {
                    if let onClose {
                        onClose()
                    } else {
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }

            Divider()

            Toggle("Always-on continuous listening", isOn: Binding(
                get: { settings.continuousListening },
                set: { newValue in
                    settings.continuousListening = newValue
                    onContinuousChanged(newValue)
                }
            ))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Voice Threshold")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("\(Int(settings.voiceThreshold * 100))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // Live microphone meter with threshold marker
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.22))
                            .frame(height: 8)

                        Capsule()
                            .fill(voiceEngine.audioLevel >= Float(settings.voiceThreshold) ? Color.mint : Color.cyan.opacity(0.75))
                            .frame(width: max(2, geo.size.width * CGFloat(voiceEngine.audioLevel)), height: 8)
                            .animation(.linear(duration: 0.06), value: voiceEngine.audioLevel)

                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2, height: 14)
                            .offset(x: max(0, geo.size.width * CGFloat(settings.voiceThreshold) - 1))
                    }
                }
                .frame(height: 14)

                Slider(value: $settings.voiceThreshold, in: 0.12...0.75)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Silence Auto-Run Delay")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(String(format: "%.1fs", settings.silenceTimeout))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $settings.silenceTimeout, in: 0.8...4.0, step: 0.1)
            }

            Toggle("Speak replies aloud", isOn: $settings.speakReplies)
            Toggle("Ask confirmation before risky actions", isOn: $settings.confirmActions)

            HStack {
                Text("Sky Voice (Gemini)")
                Spacer()
                Picker("", selection: $settings.geminiTTSVoice) {
                    ForEach(GeminiTTSService.femaleVoices, id: \.self) { voice in
                        Text(voice).tag(voice)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }

            HStack {
                Text("Default Browser")
                Spacer()
                Picker("", selection: $settings.defaultBrowser) {
                    Text("Google Chrome").tag("Google Chrome")
                    Text("Safari").tag("Safari")
                }
                .labelsHidden()
                .frame(width: 150)
            }

            Divider()

            Text("AI Planner (Optional)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            Picker("Provider", selection: $settings.provider) {
                ForEach(LLMProvider.allCases) { p in
                    Text(p.rawValue).tag(p)
                }
            }

            if settings.provider == .gemini || settings.provider == .openai {
                SecureField("\(settings.provider.rawValue) API Key", text: $settings.apiKey)
                    .textFieldStyle(.roundedBorder)
                TextField("Model (e.g. \(settings.provider.defaultModel))", text: $settings.model)
                    .textFieldStyle(.roundedBorder)
            } else if settings.provider == .ollama {
                TextField("Ollama URL", text: $settings.ollamaURL)
                    .textFieldStyle(.roundedBorder)
                TextField("Model (e.g. llama3.2)", text: $settings.model)
                    .textFieldStyle(.roundedBorder)
            }

            if settings.provider != .none {
                Toggle("Prefer AI for every command", isOn: $settings.preferLLM)
                    .font(.system(size: 11.5))
            }

            Divider()

            HStack(spacing: 8) {
                Button("Accessibility") { openPrivacyPane("Privacy_Accessibility") }
                Button("Automation") { openPrivacyPane("Privacy_Automation") }
                Button("Microphone") { openPrivacyPane("Privacy_Microphone") }
                Spacer()
            }
            .controlSize(.small)
        }
        .padding(16)
        }
        .frame(width: 400)
        .frame(minHeight: 460, maxHeight: 620)
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
