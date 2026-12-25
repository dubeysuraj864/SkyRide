import SwiftUI

enum SkyPhase: Equatable {
    case idle        // Calm luminous sapphire/cyan/magenta glass orb
    case listening   // Armed & ready (bright cyan/magenta/gold glow)
    case speakingIn  // Live user voice (expanded, vibrant, zero flicker)
    case thinking    // Precision orbital compute arc
    case executing   // Clean cyan/magenta sweep
    case speaking    // Warm pearlescent bloom
    case done        // Crisp emerald-cyan confirmation glint
    case error       // Soft muted coral rim
}

/// Luminous Siri-inspired glass orb matching SkyRide's app icon palette:
/// deep sapphire sphere with cyan, electric magenta-violet, and warm peach-gold silk ribbons.
/// Zero flicker: pure continuous-time Canvas math with no competing implicit `.animation()`.
struct SiriOrbView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: SkyPhase
    let audioLevel: Float
    let size: CGFloat

    init(phase: SkyPhase, audioLevel: Float, size: CGFloat = 48) {
        self.phase = phase
        self.audioLevel = audioLevel
        self.size = size
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let colors = palette(for: phase)
            let level = Double(min(max(audioLevel, 0), 1))
            let energy: Double = {
                switch phase {
                case .idle: return 0.24 + sin(t * 1.1) * 0.03
                case .listening: return 0.34 + level * 0.24 + sin(t * 1.7) * 0.04
                case .speakingIn: return 0.42 + level * 0.50
                case .thinking: return 0.54 + sin(t * 2.8) * 0.07
                case .executing: return 0.48 + sin(t * 2.4) * 0.05
                case .speaking: return 0.46 + sin(t * 3.8) * 0.10
                case .done: return 0.36
                case .error: return 0.28
                }
            }()

            let scale = 1.0 + (phase == .speakingIn ? level * 0.09 : 0.0)

            ZStack {
                // Soft chromatic ambient aura
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                colors.cyan.opacity(0.32 + energy * 0.16),
                                colors.magenta.opacity(0.20 + energy * 0.10),
                                .clear
                            ],
                            center: .center,
                            startRadius: size * 0.22,
                            endRadius: size * 0.78
                        )
                    )
                    .frame(width: size * 1.56, height: size * 1.56)

                // Deep royal sapphire glass core (matches app icon background)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.12, green: 0.20, blue: 0.48).opacity(0.95),
                                Color(red: 0.06, green: 0.09, blue: 0.26).opacity(0.98)
                            ],
                            center: UnitPoint(x: 0.36, y: 0.30),
                            startRadius: 2,
                            endRadius: size * 0.62
                        )
                    )
                    .frame(width: size, height: size)

                // Luminous overlapping cyan / magenta / warm-gold silk waves
                Canvas { context, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let cx = w / 2
                    let cy = h / 2
                    let r = min(w, h) * 0.42

                    // Warm center pearlescent-gold bloom (like the reference orb!)
                    let coreRadius = r * (0.58 + energy * 0.34)
                    let centerPt = CGPoint(x: cx + sin(t * 0.8) * r * 0.08, y: cy + cos(t * 0.7) * r * 0.08)
                    let coreGrad = Gradient(colors: [
                        colors.gold.opacity(0.62 + energy * 0.25),
                        colors.magenta.opacity(0.38 + energy * 0.18),
                        colors.cyan.opacity(0.24),
                        .clear
                    ])
                    context.fill(
                        Path(ellipseIn: CGRect(x: centerPt.x - coreRadius, y: centerPt.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2)),
                        with: .radialGradient(coreGrad, center: centerPt, startRadius: 0, endRadius: coreRadius)
                    )

                    let speed = phase == .thinking ? 2.5 : (phase == .speakingIn ? 2.1 : 1.1)
                    let ribbons: [(Color, Double, Double, Double, Double)] = [
                        (colors.cyan, 0.92, 0.0, 1.0, 2.2),
                        (colors.magenta, 0.88, 2.05, 1.25, 2.0),
                        (colors.gold, 0.82, 4.1, 0.9, 1.65)
                    ]

                    for (color, alpha, offset, freq, lineW) in ribbons {
                        var path = Path()
                        let steps = 72
                        let baseR = r * (0.56 + energy * 0.18)
                        let wobble = r * (0.16 + energy * 0.15)

                        for i in 0...steps {
                            let theta = (Double(i) / Double(steps)) * .pi * 2.0
                            let mod1 = sin(theta * 2.0 + t * speed * freq + offset) * wobble
                            let mod2 = cos(theta * 3.0 - t * speed * 0.6 + offset * 1.3) * (wobble * 0.42)
                            let rad = baseR + mod1 + mod2
                            let x = cx + cos(theta) * rad
                            let y = cy + sin(theta) * rad
                            if i == 0 {
                                path.move(to: CGPoint(x: x, y: y))
                            } else {
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        path.closeSubpath()

                        let opacity = phase == .idle ? alpha * 0.62 : alpha * (0.70 + energy * 0.28)
                        context.stroke(
                            path,
                            with: .color(color.opacity(opacity)),
                            style: StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Precision compute arc while thinking/executing
                    if phase == .thinking || phase == .executing {
                        var arc = Path()
                        let startAngle = Angle.radians(t * 3.4)
                        let endAngle = Angle.radians(t * 3.4 + .pi * 0.85)
                        arc.addArc(center: CGPoint(x: cx, y: cy), radius: r * 1.05, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                        context.stroke(
                            arc,
                            with: .color(.white.opacity(0.90)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                    }
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .blendMode(.screen)

                // Curved glass specular highlight (matches the crisp glass dome in the icon)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.36), .white.opacity(0.05), .clear],
                            startPoint: .topLeading,
                            endPoint: UnitPoint(x: 0.58, y: 0.58)
                        )
                    )
                    .frame(width: size * 0.90, height: size * 0.90)
                    .mask(
                        Ellipse()
                            .frame(width: size * 0.74, height: size * 0.44)
                            .offset(y: -size * 0.20)
                    )
                    .allowsHitTesting(false)

                // Prismatic cyan-magenta glass rim
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                colors.cyan.opacity(0.75),
                                colors.magenta.opacity(0.70),
                                colors.gold.opacity(0.65),
                                colors.cyan.opacity(0.75)
                            ],
                            center: .center
                        ),
                        lineWidth: 1.1
                    )
                    .frame(width: size, height: size)
            }
            .scaleEffect(scale)
        }
        .frame(width: size + 24, height: size + 24)
    }

    private struct OrbPalette {
        let cyan: Color
        let magenta: Color
        let gold: Color
    }

    private func palette(for phase: SkyPhase) -> OrbPalette {
        switch phase {
        case .error:
            return OrbPalette(
                cyan: Color(red: 1.00, green: 0.36, blue: 0.42),
                magenta: Color(red: 0.92, green: 0.22, blue: 0.45),
                gold: Color(red: 1.00, green: 0.68, blue: 0.52)
            )
        case .done:
            return OrbPalette(
                cyan: Color(red: 0.20, green: 0.94, blue: 0.80),
                magenta: Color(red: 0.30, green: 0.76, blue: 1.00),
                gold: Color(red: 0.88, green: 1.00, blue: 0.94)
            )
        default:
            // Unified cyan + magenta-violet + warm peach-gold matching the app icon!
            return OrbPalette(
                cyan: Color(red: 0.14, green: 0.86, blue: 1.00),
                magenta: Color(red: 0.86, green: 0.28, blue: 0.96),
                gold: Color(red: 1.00, green: 0.74, blue: 0.54)
            )
        }
    }
}
