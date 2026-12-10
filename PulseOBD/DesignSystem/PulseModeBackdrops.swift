import SwiftUI

/// Renders the signature atmospheric canvas behind every PulseOBD Android screen
/// (`ECO` topographic contours, `NORMAL` map route curve, `SPORT` light beam, `N` racing circuit & curbs).
struct PulseModeBackdrop: View {
    let mode: PulseDriveMode
    let isDark: Bool
    var elantraNBranding: Bool = true
    var ignoresSafeArea: Bool = true

    var body: some View {
        let base = ZStack {
            baseGradient
            Canvas { ctx, size in
                switch mode {
                case .eco:
                    drawEcoContours(ctx: ctx, size: size)
                case .normal:
                    drawNormalGridRoute(ctx: ctx, size: size)
                case .sport:
                    drawSportStreak(ctx: ctx, size: size)
                case .n:
                    drawNTrack(ctx: ctx, size: size)
                }
            }
        }
        if ignoresSafeArea {
            base.ignoresSafeArea()
        } else {
            base
        }
    }

    private var baseGradient: some View {
        let colors: [Color] = switch (mode, isDark) {
        case (.eco, true):
            [Color(dcfString: "#08100f"), Color(dcfString: "#0b1715"), Color(dcfString: "#07100f")]
        case (.eco, false):
            [Color(dcfString: "#e5eeec"), Color(dcfString: "#eef4f2"), Color(dcfString: "#dde9e5")]
        case (.normal, true):
            [Color(dcfString: "#090b0f"), Color(dcfString: "#10141c"), Color(dcfString: "#0b0d11")]
        case (.normal, false):
            [Color(dcfString: "#eaedf0"), Color(dcfString: "#f3f5f7"), Color(dcfString: "#e4e8ec")]
        case (.sport, true):
            [Color(dcfString: "#100c09"), Color(dcfString: "#1c130d"), Color(dcfString: "#0d0907")]
        case (.sport, false):
            [Color(dcfString: "#f4ece4"), Color(dcfString: "#faf4ef"), Color(dcfString: "#eedfd3")]
        case (.n, true):
            [Color(dcfString: "#070c14"), Color(dcfString: "#0b1424"), Color(dcfString: "#060a11")]
        case (.n, false):
            [Color(dcfString: "#e4ecf5"), Color(dcfString: "#eef3f9"), Color(dcfString: "#dde7f3")]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - ECO Topographic Contours

    private func drawEcoContours(ctx: GraphicsContext, size: CGSize) {
        let strokeColor = isDark ? Color(dcfString: "#3bb69f") : Color(dcfString: "#148f77")
        let centers: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: size.width * 0.56, y: size.height * 0.72), 1.0, 0.9),
            (CGPoint(x: size.width * 0.30, y: size.height * 0.22), 0.8, 0.7),
            (CGPoint(x: size.width * 0.85, y: size.height * 0.42), 0.75, 0.65)
        ]

        for (center, rxMul, ryMul) in centers {
            for ring in 1...10 {
                let r = CGFloat(ring) * 34.0
                var path = Path()
                let steps = 40
                for i in 0...steps {
                    let t = Double(i) / Double(steps) * .pi * 2.0
                    let wobble = sin(t * 3.0 + Double(ring) * 0.6) * 14.0
                        + cos(t * 2.0 - Double(ring) * 0.4) * 10.0
                    let x = center.x + cos(t) * (r * rxMul + wobble)
                    let y = center.y + sin(t) * (r * ryMul * 1.15 - wobble * 0.6)
                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                path.closeSubpath()
                let opacity = isDark ? (0.14 - Double(ring) * 0.009) : (0.18 - Double(ring) * 0.011)
                ctx.stroke(path, with: .color(strokeColor.opacity(max(0.03, opacity))), lineWidth: 1.0)
            }
        }
    }

    // MARK: - NORMAL Navigation Grid + Route Curve

    private func drawNormalGridRoute(ctx: GraphicsContext, size: CGSize) {
        let gridColor = isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.06)
        let cols = 7
        let rows = 10
        for c in 0...cols {
            let x = CGFloat(c) * (size.width / CGFloat(cols))
            var p = Path()
            p.move(to: CGPoint(x: x + size.width * 0.12, y: 0))
            p.addLine(to: CGPoint(x: x - size.width * 0.12, y: size.height))
            ctx.stroke(p, with: .color(gridColor), lineWidth: 0.75)
        }
        for r in 0...rows {
            let y = CGFloat(r) * (size.height / CGFloat(rows))
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y - size.height * 0.04))
            p.addLine(to: CGPoint(x: size.width, y: y + size.height * 0.04))
            ctx.stroke(p, with: .color(gridColor), lineWidth: 0.75)
        }

        // Dashed horizon curve
        var dashed = Path()
        dashed.move(to: CGPoint(x: -20, y: size.height * 0.34))
        dashed.addQuadCurve(
            to: CGPoint(x: size.width + 20, y: size.height * 0.62),
            control: CGPoint(x: size.width * 0.60, y: size.height * 0.56)
        )
        ctx.stroke(
            dashed,
            with: .color(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)),
            style: StrokeStyle(lineWidth: 1.2, dash: [6, 6])
        )

        // Warm amber route trace & waypoint halo
        var route = Path()
        let p0 = CGPoint(x: size.width * 0.18, y: size.height * 0.88)
        let p1 = CGPoint(x: size.width * 0.62, y: size.height * 0.54)
        let c1 = CGPoint(x: size.width * 0.44, y: size.height * 0.72)
        let c2 = CGPoint(x: size.width * 0.40, y: size.height * 0.58)
        route.move(to: p0)
        route.addCurve(to: p1, control1: c1, control2: c2)

        let amber = Color(dcfString: "#e88b3a")
        ctx.stroke(route, with: .color(amber.opacity(0.22)), lineWidth: 8)
        ctx.stroke(route, with: .color(amber.opacity(0.75)), lineWidth: 2)

        let wp = CGPoint(x: size.width * 0.50, y: size.height * 0.59)
        ctx.stroke(
            Path(ellipseIn: CGRect(x: wp.x - 24, y: wp.y - 24, width: 48, height: 48)),
            with: .color(amber.opacity(0.26)),
            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
        )
        ctx.fill(
            Path(ellipseIn: CGRect(x: wp.x - 4.5, y: wp.y - 4.5, width: 9, height: 9)),
            with: .color(amber)
        )
    }

    // MARK: - SPORT Diagonal Light Streak

    private func drawSportStreak(ctx: GraphicsContext, size: CGSize) {
        let warm = Color(dcfString: isDark ? "#f97316" : "#ea580c")
        var beam = Path()
        beam.move(to: CGPoint(x: size.width * 1.15, y: size.height * 0.12))
        beam.addLine(to: CGPoint(x: -size.width * 0.15, y: size.height * 0.78))

        ctx.stroke(beam, with: .color(warm.opacity(isDark ? 0.14 : 0.12)), lineWidth: 52)
        ctx.stroke(beam, with: .color(warm.opacity(isDark ? 0.28 : 0.22)), lineWidth: 16)
        ctx.stroke(beam, with: .color(warm.opacity(isDark ? 0.65 : 0.45)), lineWidth: 2.5)

        var secondary = Path()
        secondary.move(to: CGPoint(x: size.width * 0.92, y: -20))
        secondary.addLine(to: CGPoint(x: size.width * 0.05, y: size.height + 20))
        ctx.stroke(secondary, with: .color(warm.opacity(0.14)), lineWidth: 1.5)
    }

    // MARK: - N Mode Performance Track & Livery Sash

    private func drawNTrack(ctx: GraphicsContext, size: CGSize) {
        let nBlue = Color(dcfString: "#1d6fe8")
        let nRed = Color(dcfString: "#e11d48")

        // Subtle checkered fade near top edge
        let tile: CGFloat = 14
        for row in 0..<8 {
            for col in 0..<Int(ceil(size.width / tile)) where (row + col).isMultiple(of: 2) {
                let alpha = (1.0 - Double(row) / 8.0) * (isDark ? 0.035 : 0.04)
                ctx.fill(
                    Path(CGRect(x: CGFloat(col) * tile, y: CGFloat(row) * tile, width: tile, height: tile)),
                    with: .color((isDark ? Color.white : Color.black).opacity(alpha))
                )
            }
        }

        // Diagonal blue & red N livery stripes
        if elantraNBranding {
            var blueSash = Path()
            blueSash.move(to: CGPoint(x: -40, y: size.height * 0.14))
            blueSash.addLine(to: CGPoint(x: size.width * 0.95, y: size.height * 0.72))
            ctx.stroke(blueSash, with: .color(nBlue.opacity(isDark ? 0.20 : 0.18)), lineWidth: 44)
            ctx.stroke(blueSash, with: .color(nBlue.opacity(isDark ? 0.42 : 0.34)), lineWidth: 6)

            var redSash = Path()
            redSash.move(to: CGPoint(x: size.width * 0.06, y: size.height * 0.04))
            redSash.addLine(to: CGPoint(x: size.width + 40, y: size.height * 0.62))
            ctx.stroke(redSash, with: .color(nRed.opacity(isDark ? 0.32 : 0.24)), lineWidth: 5)
        }

        // Lower circuit outline with red/white apex curbs
        let circuit = nCircuitPath(in: CGRect(
            x: size.width * 0.06,
            y: size.height * 0.44,
            width: size.width * 0.88,
            height: size.height * 0.44
        ))

        let roadColor = isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
        ctx.stroke(circuit, with: .color(roadColor), style: StrokeStyle(lineWidth: 22, lineCap: .round, lineJoin: .round))

        // Corner apex curbs (trimmed to curved braking/apex zones rather than straights)
        let curbRanges: [(CGFloat, CGFloat)] = [(0.11, 0.24), (0.37, 0.50), (0.68, 0.83)]
        for (t0, t1) in curbRanges {
            let trimmed = circuit.trimmedPath(from: t0, to: t1)
            ctx.stroke(trimmed, with: .color(nRed.opacity(0.85)), style: StrokeStyle(lineWidth: 20, lineCap: .butt, dash: [5, 7]))
        }

        ctx.stroke(circuit, with: .color((isDark ? Color.white : Color.black).opacity(0.18)), style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
        ctx.stroke(circuit, with: .color(nBlue.opacity(isDark ? 0.90 : 0.82)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    private func nCircuitPath(in rect: CGRect) -> Path {
        var p = Path()
        let x0 = rect.minX, x1 = rect.maxX, w = rect.width
        let y0 = rect.minY, y1 = rect.maxY, h = rect.height
        p.move(to: CGPoint(x: x0 + w * 0.48, y: y1 - h * 0.05))
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.04, y: y0 + h * 0.68),
            control1: CGPoint(x: x0 + w * 0.14, y: y1 - h * 0.02),
            control2: CGPoint(x: x0 + w * 0.02, y: y1 - h * 0.16)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.28, y: y0 + h * 0.36),
            control1: CGPoint(x: x0 + w * 0.06, y: y0 + h * 0.48),
            control2: CGPoint(x: x0 + w * 0.22, y: y0 + h * 0.44)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.44, y: y0 + h * 0.08),
            control1: CGPoint(x: x0 + w * 0.36, y: y0 + h * 0.25),
            control2: CGPoint(x: x0 + w * 0.28, y: y0 + h * 0.06)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.66, y: y0 + h * 0.26),
            control1: CGPoint(x: x0 + w * 0.62, y: y0 + h * 0.10),
            control2: CGPoint(x: x0 + w * 0.56, y: y0 + h * 0.28)
        )
        p.addCurve(
            to: CGPoint(x: x1 - w * 0.04, y: y0 + h * 0.56),
            control1: CGPoint(x: x0 + w * 0.80, y: y0 + h * 0.22),
            control2: CGPoint(x: x1 - w * 0.02, y: y0 + h * 0.36)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.48, y: y1 - h * 0.05),
            control1: CGPoint(x: x1 - w * 0.06, y: y1 - h * 0.08),
            control2: CGPoint(x: x0 + w * 0.72, y: y1 - h * 0.07)
        )
        p.closeSubpath()
        return p
    }
}

/// Compact Drive Mode artwork card used in Settings & the Drive Mode picker sheet.
struct PulseModeArtworkThumbnail: View {
    let mode: PulseDriveMode
    let isDark: Bool
    let elantraNBranding: Bool

    var body: some View {
        ZStack {
            PulseModeBackdrop(mode: mode, isDark: isDark, elantraNBranding: elantraNBranding, ignoresSafeArea: false)
                .allowsHitTesting(false)
        }
        .clipped()
    }
}

/// Slanted `N` performance monogram with accent stripe matching the Android header badge.
struct PulseNMonogram: View {
    let accentColor: Color
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let skew: CGFloat = w * 0.22
            let strokeW: CGFloat = w * 0.19

            var leftLeg = Path()
            leftLeg.move(to: CGPoint(x: skew * 0.4, y: h))
            leftLeg.addLine(to: CGPoint(x: skew * 1.4, y: 0))
            leftLeg.addLine(to: CGPoint(x: skew * 1.4 + strokeW, y: 0))
            leftLeg.addLine(to: CGPoint(x: w * 0.52 + strokeW, y: h))
            leftLeg.addLine(to: CGPoint(x: w * 0.52, y: h))
            leftLeg.addLine(to: CGPoint(x: skew * 1.15, y: h * 0.32))
            leftLeg.addLine(to: CGPoint(x: skew * 0.4 + strokeW, y: h))
            leftLeg.closeSubpath()

            var midBridge = Path()
            midBridge.move(to: CGPoint(x: w * 0.50, y: h))
            midBridge.addLine(to: CGPoint(x: w * 0.70, y: 0))
            midBridge.addLine(to: CGPoint(x: w * 0.70 + strokeW, y: 0))
            midBridge.addLine(to: CGPoint(x: w * 0.50 + strokeW, y: h))
            midBridge.closeSubpath()

            let mainInk = isDark ? Color.white : Color(dcfString: "#111214")
            ctx.fill(leftLeg, with: .color(mainInk))
            ctx.fill(midBridge, with: .color(mainInk))

            var accentBar = Path()
            accentBar.move(to: CGPoint(x: w * 0.72, y: h))
            accentBar.addLine(to: CGPoint(x: w - strokeW * 0.65, y: 0))
            accentBar.addLine(to: CGPoint(x: w, y: 0))
            accentBar.addLine(to: CGPoint(x: w * 0.72 + strokeW * 0.65, y: h))
            accentBar.closeSubpath()
            ctx.fill(accentBar, with: .color(accentColor))
        }
        .frame(width: 28, height: 18)
    }
}

/// Clean Elantra N side-profile wireframe + highlighted brake calipers + blue/red N livery divider
/// matching the left drawer header in the Android app (`02-drawer.png`).
struct ElantraNSideArtwork: View {
    let accentColor: Color
    let inkColor: Color
    let showLiveryStripe: Bool

    var body: some View {
        VStack(spacing: 8) {
            Canvas { ctx, size in
                let w = size.width
                let h = size.height
                let line = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                let dim = StrokeStyle(lineWidth: 0.7, lineCap: .round, lineJoin: .round)

                // Fastback upper roofline, hood, front aero bumper, trunk & spoiler
                var bodyPath = Path()
                bodyPath.move(to: CGPoint(x: w * 0.05, y: h * 0.76))
                bodyPath.addLine(to: CGPoint(x: w * 0.04, y: h * 0.63))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.24, y: h * 0.44), control: CGPoint(x: w * 0.08, y: h * 0.48))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.52, y: h * 0.16), control: CGPoint(x: w * 0.36, y: h * 0.25))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.87, y: h * 0.38), control: CGPoint(x: w * 0.73, y: h * 0.14))
                bodyPath.addLine(to: CGPoint(x: w * 0.94, y: h * 0.31)) // N rear wing
                bodyPath.addLine(to: CGPoint(x: w * 0.92, y: h * 0.41))
                bodyPath.addLine(to: CGPoint(x: w * 0.96, y: h * 0.64))
                bodyPath.addLine(to: CGPoint(x: w * 0.92, y: h * 0.76))
                bodyPath.addLine(to: CGPoint(x: w * 0.83, y: h * 0.76))
                bodyPath.addArc(center: CGPoint(x: w * 0.74, y: h * 0.74), radius: h * 0.19, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
                bodyPath.addLine(to: CGPoint(x: w * 0.31, y: h * 0.76))
                bodyPath.addArc(center: CGPoint(x: w * 0.22, y: h * 0.74), radius: h * 0.19, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
                bodyPath.closeSubpath()

                ctx.stroke(bodyPath, with: .color(inkColor.opacity(0.60)), style: line)

                // Window daylight opening
                var greenhouse = Path()
                greenhouse.move(to: CGPoint(x: w * 0.29, y: h * 0.42))
                greenhouse.addQuadCurve(to: CGPoint(x: w * 0.53, y: h * 0.21), control: CGPoint(x: w * 0.39, y: h * 0.24))
                greenhouse.addQuadCurve(to: CGPoint(x: w * 0.80, y: h * 0.39), control: CGPoint(x: w * 0.71, y: h * 0.20))
                greenhouse.closeSubpath()
                ctx.stroke(greenhouse, with: .color(inkColor.opacity(0.36)), style: dim)

                // Signature Elantra parametric Z-crease along doors
                var doorLine = Path()
                doorLine.move(to: CGPoint(x: w * 0.34, y: h * 0.56))
                doorLine.addLine(to: CGPoint(x: w * 0.62, y: h * 0.58))
                doorLine.addLine(to: CGPoint(x: w * 0.78, y: h * 0.46))
                ctx.stroke(doorLine, with: .color(inkColor.opacity(0.28)), style: dim)

                // Front & rear wheels + accented calipers
                for cx in [w * 0.22, w * 0.74] {
                    let cy = h * 0.74
                    let r = h * 0.175
                    ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(inkColor.opacity(0.65)), style: line)
                    let rim = r * 0.68
                    ctx.stroke(Path(ellipseIn: CGRect(x: cx - rim, y: cy - rim, width: rim * 2, height: rim * 2)), with: .color(inkColor.opacity(0.38)), style: dim)
                    for spoke in 0..<5 {
                        let a = Double(spoke) * (.pi * 2.0 / 5.0) - 0.3
                        var sp = Path()
                        sp.move(to: CGPoint(x: cx, y: cy))
                        sp.addLine(to: CGPoint(x: cx + cos(a) * rim, y: cy + sin(a) * rim))
                        ctx.stroke(sp, with: .color(inkColor.opacity(0.32)), style: dim)
                    }
                    ctx.fill(
                        Path(roundedRect: CGRect(x: cx + rim * 0.25, y: cy - rim * 0.32, width: rim * 0.36, height: rim * 0.54), cornerRadius: 2),
                        with: .color(accentColor)
                    )
                }
            }
            .frame(height: 82)

            if showLiveryStripe {
                HStack(spacing: 3) {
                    Rectangle().fill(Color(dcfString: "#1d6fe8"))
                    Rectangle().fill(Color(dcfString: "#e11d48")).frame(width: 28)
                }
                .frame(height: 2)
                .clipShape(Capsule())
            }
        }
    }
}
