import SwiftUI

private struct SeasonalSeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    init(key: String) {
        self.init(seed: Self.fnv1a64(key))
    }

    static func fnv1a64(_ string: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> Double {
        Double(nextUInt64() >> 11) / Double(1 << 53)
    }

    mutating func nextCGFloat(in range: ClosedRange<CGFloat>) -> CGFloat {
        let unit = CGFloat(nextUnit())
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }
}

/// Sculpted Canvas snow cap with deterministic per-slot seeded curves, smooth corner tapering,
/// internal pillow highlights, clipped frost speckles, and slender curved glass icicles.
struct SeasonalSnowCapOverlay: View {
    let seedKey: String
    var cornerRadius: CGFloat = 16
    var capHeight: CGFloat = 13
    var icicleMaxLength: CGFloat = 22

    var body: some View {
        let totalHeight = capHeight + icicleMaxLength + 10
        Canvas { context, size in
            let width = size.width
            guard width > 28 else { return }

            var rng = SeasonalSeededRNG(key: seedKey)
            let radius = min(cornerRadius, width * 0.25)

            // Deterministic harmonic parameters per slot
            let phaseA = rng.nextCGFloat(in: 0...(2 * .pi))
            let phaseB = rng.nextCGFloat(in: 0...(2 * .pi))
            let phaseC = rng.nextCGFloat(in: 0...(2 * .pi))
            let freqA = rng.nextCGFloat(in: 3.2...5.4)
            let freqB = rng.nextCGFloat(in: 6.5...9.8)
            let freqC = rng.nextCGFloat(in: 11.0...15.5)
            let ampA = capHeight * rng.nextCGFloat(in: 0.16...0.26)
            let ampB = capHeight * rng.nextCGFloat(in: 0.09...0.16)
            let ampC = capHeight * rng.nextCGFloat(in: 0.04...0.09)

            func topY(at x: CGFloat) -> CGFloat {
                if x < radius {
                    let dx = radius - x
                    return radius - sqrt(max(0, radius * radius - dx * dx))
                } else if x > width - radius {
                    let dx = x - (width - radius)
                    return radius - sqrt(max(0, radius * radius - dx * dx))
                }
                return 0
            }

            func taperFactor(at x: CGFloat) -> CGFloat {
                let t = max(0, min(1, x / width))
                return CGFloat(pow(sin(Double(t) * .pi), 0.55))
            }

            func bottomY(at x: CGFloat) -> CGFloat {
                let t = max(0, min(1, x / width))
                let taper = taperFactor(at: x)
                let drift = ampA * sin(t * .pi * freqA + phaseA)
                    + ampB * sin(t * .pi * freqB + phaseB)
                    + ampC * cos(t * .pi * freqC + phaseC)
                let thickness = max(0, taper * (capHeight + drift))
                return topY(at: x) + thickness
            }

            // 1. Sample snow cap contour
            let steps = 72
            var topPoints: [CGPoint] = []
            var bottomPoints: [CGPoint] = []
            topPoints.reserveCapacity(steps + 1)
            bottomPoints.reserveCapacity(steps + 1)

            for i in 0...steps {
                let x = width * CGFloat(i) / CGFloat(steps)
                topPoints.append(CGPoint(x: x, y: topY(at: x)))
                bottomPoints.append(CGPoint(x: x, y: bottomY(at: x)))
            }

            var snowPath = Path()
            if let firstTop = topPoints.first {
                snowPath.move(to: firstTop)
                for pt in topPoints.dropFirst() {
                    snowPath.addLine(to: pt)
                }
                let reversedBottom = Array(bottomPoints.reversed())
                if let firstBottom = reversedBottom.first {
                    snowPath.addLine(to: firstBottom)
                    for idx in 1..<reversedBottom.count {
                        let prev = reversedBottom[idx - 1]
                        let curr = reversedBottom[idx]
                        let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                        snowPath.addQuadCurve(to: mid, control: prev)
                    }
                    if let lastBottom = reversedBottom.last {
                        snowPath.addLine(to: lastBottom)
                    }
                }
                snowPath.closeSubpath()
            }

            // 2. Slender translucent curved glass icicles hanging beneath the bottom snow rim
            let startX = max(radius * 0.95, 14)
            let endX = width - startX
            var cursorX = startX + rng.nextCGFloat(in: 4...12)

            while cursorX < endX {
                let skipRoll = rng.nextUnit()
                if skipRoll > 0.22 {
                    let taper = taperFactor(at: cursorX)
                    let rootY = bottomY(at: cursorX) - 2.0
                    let length = icicleMaxLength * taper * rng.nextCGFloat(in: 0.42...1.0)

                    if length >= 5.0 {
                        let halfBase = rng.nextCGFloat(in: 1.6...3.2) * (0.72 + 0.28 * taper)
                        let curveBend = rng.nextCGFloat(in: -1.5...1.5)
                        let tipX = cursorX + curveBend
                        let tipY = rootY + length

                        var iciclePath = Path()
                        iciclePath.move(to: CGPoint(x: cursorX - halfBase, y: rootY))
                        iciclePath.addQuadCurve(
                            to: CGPoint(x: tipX - 0.35, y: tipY - 0.5),
                            control: CGPoint(
                                x: cursorX - halfBase * 0.45 + curveBend * 0.28,
                                y: rootY + length * 0.46
                            )
                        )
                        iciclePath.addQuadCurve(
                            to: CGPoint(x: tipX + 0.35, y: tipY - 0.5),
                            control: CGPoint(x: tipX, y: tipY + 0.6)
                        )
                        iciclePath.addQuadCurve(
                            to: CGPoint(x: cursorX + halfBase, y: rootY),
                            control: CGPoint(
                                x: cursorX + halfBase * 0.40 + curveBend * 0.36,
                                y: rootY + length * 0.48
                            )
                        )
                        iciclePath.closeSubpath()

                        context.fill(
                            iciclePath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color.white.opacity(0.68),
                                    Color(red: 0.80, green: 0.93, blue: 1.0).opacity(0.42),
                                    Color(red: 0.72, green: 0.90, blue: 1.0).opacity(0.18)
                                ]),
                                startPoint: CGPoint(x: cursorX, y: rootY),
                                endPoint: CGPoint(x: tipX, y: tipY)
                            )
                        )
                        context.stroke(
                            iciclePath,
                            with: .color(Color.white.opacity(0.32)),
                            lineWidth: 0.55
                        )

                        // Inner glass specular highlight ridge
                        var highlightPath = Path()
                        highlightPath.move(to: CGPoint(x: cursorX - halfBase * 0.36, y: rootY + 1.5))
                        highlightPath.addQuadCurve(
                            to: CGPoint(x: tipX - 0.1, y: tipY - 2.0),
                            control: CGPoint(
                                x: cursorX - halfBase * 0.16 + curveBend * 0.30,
                                y: rootY + length * 0.50
                            )
                        )
                        context.stroke(
                            highlightPath,
                            with: .color(Color.white.opacity(0.76)),
                            lineWidth: 0.65
                        )
                    }
                }
                cursorX += rng.nextCGFloat(in: 16...27)
            }

            // 3. Soft underside shadow along bottom snow rim
            var rimShadow = Path()
            if let first = bottomPoints.first {
                rimShadow.move(to: CGPoint(x: first.x, y: first.y + 1.2))
                for pt in bottomPoints.dropFirst() {
                    rimShadow.addLine(to: CGPoint(x: pt.x, y: pt.y + 1.2))
                }
                context.stroke(rimShadow, with: .color(Color.black.opacity(0.16)), lineWidth: 2.2)
            }

            // 4. Fill sculpted snow cap base gradient
            context.fill(
                snowPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.98),
                        Color(red: 0.94, green: 0.98, blue: 1.0).opacity(0.96),
                        Color(red: 0.85, green: 0.93, blue: 1.0).opacity(0.94)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: capHeight * 1.45)
                )
            )

            // 5. Internal pillow radial highlights + clipped powdery frost speckles
            context.drawLayer { clipped in
                clipped.clip(to: snowPath)

                let pillowCount = max(4, Int(width / 54))
                for i in 0..<pillowCount {
                    let frac = (CGFloat(i) + 0.5) / CGFloat(pillowCount)
                    let px = frac * width + rng.nextCGFloat(in: -10...10)
                    let py = topY(at: px) + capHeight * rng.nextCGFloat(in: 0.25...0.52)
                    let pRadius = rng.nextCGFloat(in: 16...32)
                    let rect = CGRect(
                        x: px - pRadius,
                        y: py - pRadius * 0.55,
                        width: pRadius * 2,
                        height: pRadius * 1.1
                    )
                    clipped.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color.white.opacity(0.75),
                                Color.white.opacity(0.22),
                                Color.clear
                            ]),
                            center: CGPoint(x: px, y: py),
                            startRadius: 1,
                            endRadius: pRadius
                        )
                    )
                }

                let speckleCount = max(36, Int(width / 5.5))
                for _ in 0..<speckleCount {
                    let sx = rng.nextCGFloat(in: 4...(width - 4))
                    let sy = topY(at: sx) + rng.nextCGFloat(in: 0...(capHeight * 1.4))
                    let sr = rng.nextCGFloat(in: 0.55...1.6)
                    let alpha = rng.nextCGFloat(in: 0.24...0.82)
                    let isIceTint = rng.nextUnit() > 0.62
                    let dotColor = isIceTint
                        ? Color(red: 0.78, green: 0.92, blue: 1.0).opacity(alpha)
                        : Color.white.opacity(alpha)
                    let dot = Path(ellipseIn: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2))
                    clipped.fill(dot, with: .color(dotColor))
                }
            }

            // 6. Crisp glacial edge highlight
            context.stroke(snowPath, with: .color(Color.white.opacity(0.65)), lineWidth: 0.65)
        }
        .frame(maxWidth: .infinity)
        .frame(height: totalHeight)
        .allowsHitTesting(false)
    }
}

/// Gentle atmospheric falling particles overlay shown only in DiscoverView.
struct SeasonalFallingParticlesOverlay: View {
    let season: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private struct ParticleSeed {
        let xFrac: CGFloat
        let yOffset: CGFloat
        let speed: CGFloat
        let swayAmp: CGFloat
        let swayFreq: CGFloat
        let phase: CGFloat
        let radius: CGFloat
        let opacity: CGFloat
        let variant: Int
    }

    private static let seeds: [ParticleSeed] = {
        var rng = SeasonalSeededRNG(key: "maniflix-seasonal-particles-v331")
        return (0..<32).map { idx in
            ParticleSeed(
                xFrac: rng.nextCGFloat(in: 0.02...0.98),
                yOffset: rng.nextCGFloat(in: 0...900),
                speed: rng.nextCGFloat(in: 18...36),
                swayAmp: rng.nextCGFloat(in: 8...22),
                swayFreq: rng.nextCGFloat(in: 0.45...1.05),
                phase: rng.nextCGFloat(in: 0...(2 * .pi)),
                radius: rng.nextCGFloat(in: 1.5...3.8),
                opacity: rng.nextCGFloat(in: 0.22...0.58),
                variant: idx % 3
            )
        }
    }()

    var body: some View {
        let normalized = season.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isLight = ManiFlixTheme.isLight(colorScheme)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let width = size.width
                let height = size.height
                guard width > 0, height > 0 else { return }

                let t = reduceMotion ? 0 : CGFloat(timeline.date.timeIntervalSinceReferenceDate)
                let wrapHeight = height + 36

                for p in Self.seeds {
                    let y = ((p.yOffset + t * p.speed).truncatingRemainder(dividingBy: wrapHeight)) - 18
                    let x = p.xFrac * width + sin(t * p.swayFreq + p.phase) * p.swayAmp

                    let color = particleColor(season: normalized, variant: p.variant, isLight: isLight)
                    let baseAlpha = isLight ? p.opacity * 0.78 : p.opacity

                    if normalized == "christmas" && p.variant == 0 && p.radius > 2.5 {
                        // Delicate tiny snow crystal cross
                        let r = p.radius * 1.15
                        var cross = Path()
                        cross.move(to: CGPoint(x: x - r, y: y))
                        cross.addLine(to: CGPoint(x: x + r, y: y))
                        cross.move(to: CGPoint(x: x, y: y - r))
                        cross.addLine(to: CGPoint(x: x, y: y + r))
                        let diag = r * 0.7
                        cross.move(to: CGPoint(x: x - diag, y: y - diag))
                        cross.addLine(to: CGPoint(x: x + diag, y: y + diag))
                        cross.move(to: CGPoint(x: x - diag, y: y + diag))
                        cross.addLine(to: CGPoint(x: x + diag, y: y - diag))
                        context.stroke(cross, with: .color(color.opacity(baseAlpha)), lineWidth: 0.85)
                    } else {
                        let glowR = p.radius * 2.1
                        let glowRect = CGRect(x: x - glowR, y: y - glowR, width: glowR * 2, height: glowR * 2)
                        context.fill(
                            Path(ellipseIn: glowRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    color.opacity(baseAlpha),
                                    color.opacity(baseAlpha * 0.32),
                                    Color.clear
                                ]),
                                center: CGPoint(x: x, y: y),
                                startRadius: 0.2,
                                endRadius: glowR
                            )
                        )

                        let coreR = p.radius * 0.65
                        let coreRect = CGRect(x: x - coreR, y: y - coreR, width: coreR * 2, height: coreR * 2)
                        context.fill(Path(ellipseIn: coreRect), with: .color(color.opacity(min(1, baseAlpha * 1.25))))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func particleColor(season: String, variant: Int, isLight: Bool) -> Color {
        switch season {
        case "christmas":
            if isLight {
                return variant == 1 ? Color(red: 0.56, green: 0.78, blue: 0.96) : Color(red: 0.70, green: 0.86, blue: 0.98)
            }
            return variant == 1 ? Color(red: 0.84, green: 0.94, blue: 1.0) : .white
        case "tet", "newyear":
            return variant == 0 ? Color(hex: "#FBBF24") : Color(hex: "#FB7185")
        case "valentine":
            return variant == 0 ? Color(hex: "#F472B6") : Color(hex: "#FDA4AF")
        case "midautumn":
            return Color(hex: "#FBBF24")
        case "halloween":
            return variant == 0 ? Color(hex: "#F97316") : Color(hex: "#A855F7")
        default:
            return isLight ? Color(red: 0.65, green: 0.78, blue: 0.92) : .white
        }
    }
}
