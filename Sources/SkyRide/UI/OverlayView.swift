import AppKit
import SwiftUI

/// Ultra-minimal draggable, hold-pressable Siri orb.
/// - Short click: toggle continuous listening
/// - Click & drag: smoothly reposition the orb anywhere on screen (persisted!)
/// - Press & hold (0.45s): open the quick Type Command bar
/// - Right-click: quick menu (Pause/Start, Type, Reset Position, Settings, Quit)
struct OverlayView: View {
    @ObservedObject var state: AppState
    @ObservedObject var settings: SkySettings
    @State private var isHoveringOrb = false
    @State private var isPressed = false

    private var shouldShowPill: Bool {
        state.isPillExpanded || state.showTypeBar
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            // Pure colorful revolving Siri circle with native drag + tap + hold interaction
            ZStack {
                SiriOrbView(phase: state.phase, audioLevel: state.voiceEngine.audioLevel, size: 48)
                    .scaleEffect(isPressed ? 0.92 : (isHoveringOrb ? 1.08 : 1.0))
                    .animation(.spring(response: 0.24, dampingFraction: 0.70), value: isHoveringOrb)
                    .animation(.spring(response: 0.18, dampingFraction: 0.68), value: isPressed)

                OrbGestureCatcher(
                    onTap: {
                        state.toggleContinuousListening()
                    },
                    onLongPress: {
                        state.openTypeBar()
                    },
                    onPressChanged: { pressing in
                        isPressed = pressing
                    },
                    onHoverChanged: { hovering in
                        isHoveringOrb = hovering
                    }
                )
            }
            .frame(width: 72, height: 72)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sky voice assistant")
            .accessibilityValue(state.statusText)
            .accessibilityHint("Click to toggle listening, drag to reposition, or hold to type a command.")
            .contextMenu {
                Button(state.isAlwaysListening ? "Pause Listening" : "Start Listening") {
                    state.toggleContinuousListening()
                }
                Button("Type a Command…") {
                    state.openTypeBar()
                }
                Button("Reset to Top-Left") {
                    if let panel = NSApp.windows.compactMap({ $0 as? FloatingPanel }).first {
                        panel.positionAtTopLeft()
                    }
                }
                Divider()
                Button("Settings…") {
                    state.showSettings = true
                }
                Divider()
                Button("Quit SkyRide") {
                    NSApp.terminate(nil)
                }
            }

            // Ephemeral sleek pill that glides out beside the orb
            if shouldShowPill {
                VStack(alignment: .leading, spacing: 4) {
                    if state.showTypeBar {
                        HStack(spacing: 6) {
                            TextField("Ask Sky…", text: $state.typedCommand)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(minWidth: 160, maxWidth: 230)
                                .onSubmit {
                                    state.submitTypedCommand()
                                }
                            Button(action: { state.submitTypedCommand() }) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.cyan)
                            }
                            .buttonStyle(.plain)
                            Button(action: { state.closeTypeBar() }) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        if !state.displayTranscript.isEmpty {
                            Text(state.displayTranscript)
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.95))
                                .lineLimit(2)
                        }
                        HStack(spacing: 5) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 5, height: 5)
                            Text(state.statusText)
                                .font(.system(size: 11, weight: .regular, design: .rounded))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(
                    ZStack {
                        VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)
                        Color(red: 0.05, green: 0.06, blue: 0.12).opacity(0.72)
                    }
                )
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: .black.opacity(0.32), radius: 14, y: 5)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .frame(width: 404, height: 82, alignment: .leading)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: shouldShowPill)
        .sheet(isPresented: $state.showSettings) {
            SettingsView(
                settings: settings,
                voiceEngine: state.voiceEngine,
                onContinuousChanged: { enabled in
                    state.setContinuousMode(enabled)
                }
            )
        }
    }

    private var statusDotColor: Color {
        switch state.phase {
        case .listening: return .cyan
        case .speakingIn: return .mint
        case .thinking: return .purple
        case .executing: return .blue
        case .speaking: return .pink
        case .done: return .green
        case .error: return .red
        case .idle: return .white.opacity(0.4)
        }
    }
}

/// Native AppKit overlay view that cleanly separates Tap, Drag-Window, and Hold-Press.
struct OrbGestureCatcher: NSViewRepresentable {
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onPressChanged: (Bool) -> Void
    let onHoverChanged: (Bool) -> Void

    func makeNSView(context: Context) -> OrbGestureNSView {
        let view = OrbGestureNSView()
        view.onTap = onTap
        view.onLongPress = onLongPress
        view.onPressChanged = onPressChanged
        view.onHoverChanged = onHoverChanged
        return view
    }

    func updateNSView(_ nsView: OrbGestureNSView, context: Context) {
        nsView.onTap = onTap
        nsView.onLongPress = onLongPress
        nsView.onPressChanged = onPressChanged
        nsView.onHoverChanged = onHoverChanged
    }
}

final class OrbGestureNSView: NSView {
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var onPressChanged: ((Bool) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var initialMouseLocation: NSPoint = .zero
    private var initialWindowOrigin: NSPoint = .zero
    private var didDrag = false
    private var didLongPress = false
    private var longPressTimer: Timer?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        initialMouseLocation = NSEvent.mouseLocation
        initialWindowOrigin = window.frame.origin
        didDrag = false
        didLongPress = false
        onPressChanged?(true)

        longPressTimer?.invalidate()
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self, !self.didDrag else { return }
            self.didLongPress = true
            self.onPressChanged?(false)
            self.onLongPress?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - initialMouseLocation.x
        let dy = current.y - initialMouseLocation.y

        if abs(dx) > 4 || abs(dy) > 4 {
            didDrag = true
            longPressTimer?.invalidate()
            longPressTimer = nil
        }

        if didDrag {
            window.setFrameOrigin(NSPoint(x: initialWindowOrigin.x + dx, y: initialWindowOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        longPressTimer?.invalidate()
        longPressTimer = nil
        onPressChanged?(false)

        if didDrag {
            (window as? FloatingPanel)?.savePosition()
            return
        }
        if !didLongPress {
            onTap?()
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
