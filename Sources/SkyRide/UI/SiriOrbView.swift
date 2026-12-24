import SwiftUI

enum SkyPhase: Equatable {
    case idle        // Calm sleeping sapphire crystal
    case listening   // Armed & ready (icy cyan + indigo)
    case speakingIn  // Live user voice (silky luminous expansion, zero flicker)
    case thinking    // Precision orbital compute arc (violet + blue)
    case executing   // Clean cyan sweep
    case speaking    // Warm pearlescent mint/blue wave
    case done        // Crisp emerald confirmation glint
    case error       // Soft muted coral rim
}

/// Minimalist, futuristic obsidian-glass orb with fluid harmonic energy ribbons.
/// Designed for zero flicker: all motion is pure continuous-time math inside Canvas
/// with no competing implicit `.animation()` modifiers fighting `TimelineView`.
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
                case .idle: return 0.10 + sin(t * 1.1) * 0.03
                case .listening: return 0.24 + level * 0.25 + sin(t * 1.8) * 0.04
                case .speakingIn: return 0.34 + level * 0.56
                case .thinking: return 0.52 + sin(t * 3.0) * 0.08
                case .executing: return 0.46 + sin(t * 2.5) * 0.06
                case .speaking: return 0.42 + sin(t * 4.2) * 0.12
                case .done: return 0.30
                case .error: return 0.26
                }
            }()

            let scale = 1.0 + (phase == .speakingIn ? level * 0.09 : 0.0)

            ZStack {
                // Subtle soft ambient drop-glow (restrained, expensive look — no giant neon blob)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                colors.primary.opacity(phase == .idle ? 0.12 : 0.28 + energy * 0.14),
                                colors.secondary.opacity(phase == .idle ? 0.04 : 0.12),
                                .clear
                            ],
                            center: .center,
                            startRadius: size * 0.22,
                            endRadius: size * 0.78
                        )
                    )
                    .frame(width: size * 1.56, height: size * 1.56)

                // Dark obsidian sapphire glass core
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.09, green: 0.11, blue: 0.18).opacity(0.96),
                                Color(red: 0.03, green: 0.04, blue: 0.07).opacity(0.98)
                            ],
                            center: UnitPoint(x: 0.38, y: 0.32),
                            startRadius: 2,
                            endRadius: size * 0.62
                        )
                    )
                    .frame(width: size, height: size)

                // Fluid internal harmonic plasma rendered smoothly in a single Canvas
                Canvas { context, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let cx = w / 2
                    let cy = h / 2
                    let r = min(w, h) * 0.42

                    // 1. Soft internal radial aurora bloom
                    let coreRadius = r * (0.55 + energy * 0.38)
                    let centerPt = CGPoint(x: cx + sin(t * 0.9) * r * 0.12, y: cy + cos(t * 0.75) * r * 0.10)
                    let grad = Gradient(colors: [
                        colors.core.opacity(0.55 + energy * 0.30),
                        colors.primary.opacity(0.32 + energy * 0.20),
                        colors.secondary.opacity(0.12),
                        .clear
                    ])
                    context.fill(
                        Path(ellipseIn: CGRect(x: centerPt.x - coreRadius, y: centerPt.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2)),
                        with: .radialGradient(grad, center: centerPt, startRadius: 0, endRadius: coreRadius)
                    )

                    // 2. Three silky fluid orbital ribbons (continuous math, zero flickering)
                    let ribbonSpeed = phase == .thinking ? 2.6 : (phase == .speakingIn ? 2.2 : 1.15)
                    let ribbonDefs: [(Color, Double, Double, Double, Double)] = [
                        (colors.primary, 0.92, 0.0, 1.0, 1.9),
                        (colors.secondary, 0.78, 2.1, 1.35, 1.5),
                        (colors.core, 0.66, 4.2, 0.85, 1.15)
                    ]

                    for (color, alpha, offset, freq, lineW) in ribbonDefs {
                        var path = Path()
                        let steps = 72
                        let baseR = r * (0.52 + energy * 0.22)
                        let wobble = r * (0.14 + energy * 0.18)

                        for i in 0...steps {
                            let theta = (Double(i) / Double(steps)) * .pi * 2.0
                            let mod1 = sin(theta * 2.0 + t * ribbonSpeed * freq + offset) * wobble
                            let mod2 = cos(theta * 3.0 - t * ribbonSpeed * 0.65 + offset * 1.4) * (wobble * 0.45)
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

                        let opacity = phase == .idle ? alpha * 0.35 : alpha * (0.55 + energy * 0.35)
                        context.stroke(
                            path,
                            with: .color(color.opacity(opacity)),
                            style: StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // 3. Precision orbital telemetry arc (visible subtly when listening/thinking/executing)
                    if phase == .thinking || phase == .executing {
                        var arc = Path()
                        let startAngle = Angle.radians(t * 3.4)
                        let endAngle = Angle.radians(t * 3.4 + .pi * 0.85)
                        arc.addArc(center: CGPoint(x: cx, y: cy), radius: r * 1.06, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                        context.stroke(
                            arc,
                            with: .color(colors.core.opacity(0.88)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                    }
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .blendMode(.screen)

                // Curved glass specular reflection (gives real VisionOS / sapphire lens depth)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(phase == .idle ? 0.16 : 0.28),
                                .white.opacity(0.03),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: UnitPoint(x: 0.55, y: 0.55)
                        )
                    )
                    .frame(width: size * 0.90, height: size * 0.90)
                    .mask(
                        Ellipse()
                            .frame(width: size * 0.72, height: size * 0.42)
                            .offset(y: -size * 0.21)
                    )
                    .allowsHitTesting(false)

                // Ultra-crisp hairline crystal rim
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(phase == .idle ? 0.24 : 0.48),
                                colors.primary.opacity(phase == .idle ? 0.16 : 0.42),
                                .white.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.95
                    )
                    .frame(width: size, height: size)
            }
            .scaleEffect(scale)
        }
        .frame(width: size + 24, height: size + 24)
    }

    private struct OrbPalette {
        let primary: Color
        let secondary: Color
        let core: Color
    }

    private func palette(for phase: SkyPhase) -> OrbPalette {
        switch phase {
        case .idle:
            return OrbPalette(
                primary: Color(red: 0.32, green: 0.48, blue: 0.85),
                secondary: Color(red: 0.22, green: 0.28, blue: 0.58),
                core: Color(red: 0.72, green: 0.82, blue: 1.00)
            )
        case .listening:
            return OrbPalette(
                primary: Color(red: 0.22, green: 0.76, blue: 1.00),
                secondary: Color(red: 0.38, green: 0.40, blue: 0.98),
                core: Color(red: 0.82, green: 0.96, blue: 1.00)
            )
        case .speakingIn:
            return OrbPalette(
                primary: Color(red: 0.20, green: 0.88, blue: 1.00),
                secondary: Color(red: 0.56, green: 0.38, blue: 1.00),
                core: Color(red: 0.95, green: 0.98, blue: 1.00)
            )
        case .thinking:
            return OrbPalette(
                primary: Color(red: 0.58, green: 0.42, blue: 1.00),
                secondary: Color(red: 0.24, green: 0.62, blue: 1.00),
                core: Color(red: 0.90, green: 0.86, blue: 1.00)
            )
        case .executing:
            return OrbPalette(
                primary: Color(red: 0.18, green: 0.82, blue: 1.00),
                secondary: Color(red: 0.16, green: 0.54, blue: 0.98),
                core: Color(red: 0.80, green: 0.97, blue: 1.00)
            )
        case .speaking:
            return OrbPalette(
                primary: Color(red: 0.36, green: 0.88, blue: 0.84),
                secondary: Color(red: 0.48, green: 0.56, blue: 1.00),
                core: Color(red: 0.90, green: 1.00, blue: 0.98)
            )
        case .done:
            return OrbPalette(
                primary: Color(red: 0.24, green: 0.88, blue: 0.66),
                secondary: Color(red: 0.20, green: 0.72, blue: 0.96),
                core: Color(red: 0.84, green: 1.00, blue: 0.92)
            )
        case .error:
            return OrbPalette(
                primary: Color(red: 0.98, green: 0.38, blue: 0.40),
                secondary: Color(red: 0.72, green: 0.22, blue: 0.32),
                core: Color(red: 1.00, green: 0.78, blue: 0.76)
            )
        }
    }
}
