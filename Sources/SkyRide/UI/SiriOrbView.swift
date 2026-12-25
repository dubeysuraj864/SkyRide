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

/// Clean, authentic Apple-Siri-style floating orb rendered from the bundled high-res sphere asset.
/// Zero wobbly code-drawn tubes, zero outer glow — just smooth continuous rotation and gentle
/// voice-reactive breathing that matches the SkyRide app icon 1:1.
struct SiriOrbView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: SkyPhase
    let audioLevel: Float
    let size: CGFloat

    private static let orbImage: NSImage? = {
        if let url = Bundle.main.url(forResource: "orb_core", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }()

    init(phase: SkyPhase, audioLevel: Float, size: CGFloat = 46) {
        self.phase = phase
        self.audioLevel = audioLevel
        self.size = size
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let level = Double(min(max(audioLevel, 0), 1))
            let rotationSpeed: Double = {
                switch phase {
                case .idle: return 4.0
                case .listening: return 10.0
                case .speakingIn: return 22.0
                case .thinking: return 36.0
                case .executing: return 26.0
                case .speaking: return 18.0
                case .done: return 10.0
                case .error: return 6.0
                }
            }()
            let scale: CGFloat = {
                switch phase {
                case .idle: return 1.0
                case .speakingIn: return 1.0 + CGFloat(level * 0.11)
                case .thinking, .executing: return 1.0 + CGFloat(sin(t * 4.0) * 0.025)
                default: return 1.0 + CGFloat(level * 0.04)
                }
            }()

            ZStack {
                if let nsImage = Self.orbImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees((t * rotationSpeed).truncatingRemainder(dividingBy: 360)))
                        .saturation(phase == .idle ? 0.72 : (phase == .error ? 0.35 : 1.05))
                        .opacity(phase == .idle ? 0.78 : 0.96)
                        .overlay(
                            Circle()
                                .fill(phase == .error ? Color.red.opacity(0.28) : .clear)
                        )
                } else {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.cyan, Color.purple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: size, height: size)
                }
            }
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(.white.opacity(phase == .idle ? 0.22 : 0.38), lineWidth: 0.75)
            )
            .scaleEffect(scale)
        }
        .frame(width: size + 8, height: size + 8)
    }
}
