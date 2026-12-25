import AppKit
import SwiftUI

enum SkyPhase: Equatable {
    case idle
    case listening
    case speakingIn
    case thinking
    case executing
    case speaking
    case done
    case error
}

/// Upright, non-rotating expressive SkyRide mascot.
/// Never spins or revolves — stands cleanly with subtle vertical breathing, soft mood glow,
/// clean micro-cues floating ABOVE its head (never overlapping ears/face), and automatic
/// support for per-phase pose sprites (`mascot_*.png` falling back to `orb_core.png`).
struct SiriOrbView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: SkyPhase
    let audioLevel: Float
    let size: CGFloat

    private static let fallbackImage: NSImage? = loadBundled("orb_core")
    private static let poseImages: [SkyPhase: NSImage] = {
        var map: [SkyPhase: NSImage] = [:]
        if let img = loadBundled("mascot_idle") { map[.idle] = img }
        if let img = loadBundled("mascot_listening") { map[.listening] = img; map[.speakingIn] = img }
        if let img = loadBundled("mascot_thinking") { map[.thinking] = img }
        if let img = loadBundled("mascot_executing") { map[.executing] = img }
        if let img = loadBundled("mascot_speaking") { map[.speaking] = img }
        if let img = loadBundled("mascot_done") { map[.done] = img }
        if let img = loadBundled("mascot_error") { map[.error] = img }
        return map
    }()

    private static func loadBundled(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOfFile: url.path)
    }

    init(phase: SkyPhase, audioLevel: Float, size: CGFloat = 54) {
        self.phase = phase
        self.audioLevel = audioLevel
        self.size = size
    }

    private var activeImage: NSImage? {
        Self.poseImages[phase] ?? Self.fallbackImage
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let level = Double(min(max(audioLevel, 0), 1))

            let yOffset: CGFloat = {
                switch phase {
                case .idle: return CGFloat(sin(t * 1.4) * 1.2)
                case .listening: return CGFloat(-1.0 + sin(t * 2.2) * 0.9)
                case .speakingIn: return CGFloat(-level * 4.5)
                case .thinking: return CGFloat(sin(t * 1.8) * 1.2)
                case .executing: return CGFloat(-abs(sin(t * 5.0)) * 3.2)
                case .speaking: return CGFloat(-abs(sin(t * 5.8)) * (1.2 + level * 2.8))
                case .done: return CGFloat(-abs(sin(t * 5.0)) * 3.8)
                case .error: return 2.0
                }
            }()

            let scale: CGFloat = {
                switch phase {
                case .listening: return 1.03
                case .speakingIn: return 1.03 + CGFloat(level * 0.07)
                case .error: return 0.95
                default: return 1.0
                }
            }()

            let auraColor: Color = {
                switch phase {
                case .listening, .speakingIn: return .cyan
                case .thinking: return .indigo
                case .executing: return .blue
                case .speaking: return .purple
                case .done: return .green
                case .error: return .red
                case .idle: return .clear
                }
            }()

            ZStack(alignment: .bottom) {
                if phase != .idle {
                    Ellipse()
                        .fill(auraColor.opacity(phase == .speakingIn ? 0.28 + level * 0.30 : 0.22))
                        .frame(width: size * 0.70, height: size * 0.14)
                        .blur(radius: 4)
                        .offset(y: 2)
                }

                if let nsImage = activeImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .saturation(phase == .error ? 0.42 : 1.04)
                        .brightness(phase == .error ? -0.04 : 0)
                        .scaleEffect(scale, anchor: .bottom)
                        .offset(y: yOffset)
                        .shadow(color: .black.opacity(0.20), radius: 5, x: 0, y: 3)
                        .animation(.easeInOut(duration: 0.20), value: phase)
                } else {
                    Circle()
                        .fill(LinearGradient(colors: [.cyan, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size * 0.78, height: size * 0.78)
                }
            }
        }
        .frame(width: size + 8, height: size + 10)
    }
}
