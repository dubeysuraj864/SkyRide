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

/// Renders the exact Siri-style globe (`orb_core.png`) matching the SkyRide app icon 1:1.
/// Smooth voice-reactive breathing & subtle inner rotation with zero wobbly code tubes.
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
        let fallbackPath = Bundle.main.bundlePath + "/Contents/Resources/orb_core.png"
        return NSImage(contentsOfFile: fallbackPath)
    }()

    init(phase: SkyPhase, audioLevel: Float, size: CGFloat = 48) {
        self.phase = phase
        self.audioLevel = audioLevel
        self.size = size
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let level = Double(min(max(audioLevel, 0), 1))

            let scale: CGFloat = {
                switch phase {
                case .idle: return 1.0
                case .speakingIn: return 1.0 + CGFloat(level * 0.12)
                case .thinking, .executing: return 1.0 + CGFloat(sin(t * 4.5) * 0.03)
                default: return 1.0 + CGFloat(level * 0.04)
                }
            }()

            let slowAngle: Double = {
                switch phase {
                case .idle: return 0
                case .listening: return sin(t * 0.7) * 6.0
                case .speakingIn: return sin(t * 1.6) * 12.0
                case .thinking: return (t * 28.0).truncatingRemainder(dividingBy: 360)
                case .executing: return (t * 20.0).truncatingRemainder(dividingBy: 360)
                default: return sin(t * 1.0) * 5.0
                }
            }()

            ZStack {
                if let nsImage = Self.orbImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees(slowAngle))
                        .saturation(phase == .idle ? 0.85 : (phase == .error ? 0.35 : 1.08))
                        .brightness(phase == .speakingIn ? level * 0.08 : 0.0)
                        .opacity(phase == .idle ? 0.88 : 1.0)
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
                    .strokeBorder(.white.opacity(phase == .idle ? 0.20 : 0.35), lineWidth: 0.75)
            )
            .scaleEffect(scale)
        }
        .frame(width: size + 8, height: size + 8)
    }
}
