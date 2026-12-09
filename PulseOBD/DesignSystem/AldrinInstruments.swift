import SwiftUI

/// Horizontal Range Ruler (`a-ruler`): normal range band (`p05–p95`), active marker dot, and min/median/max ends.
struct AldrinRangeRuler: View {
    let minDomain: Double
    let maxDomain: Double
    let rangeLow: Double
    let rangeHigh: Double
    let currentValue: Double?
    let unit: String
    let palette: DCFPalette
    var isOutOfRange: Bool = false

    private func norm(_ v: Double) -> CGFloat {
        let span = max(0.0001, maxDomain - minDomain)
        return CGFloat(min(1, max(0, (v - minDomain) / span)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
            GeometryReader { geo in
                let loX = norm(rangeLow) * geo.size.width
                let hiX = norm(rangeHigh) * geo.size.width
                let curX = currentValue.map { norm($0) * geo.size.width }
                let markColor = isOutOfRange ? palette.danger : palette.signalMark

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.line)
                        .frame(height: 1.5)

                    Capsule()
                        .fill(palette.signalTint)
                        .frame(width: max(8, hiX - loX), height: 6)
                        .offset(x: loX)

                    if let curX {
                        Circle()
                            .fill(markColor)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(palette.surface, lineWidth: 2))
                            .offset(x: max(0, min(geo.size.width - 9, curX - 4.5)))
                    }
                }
            }
            .frame(height: 14)

            HStack {
                Text(String(format: "%.0f", minDomain))
                Spacer()
                Text(String(format: "Normal %.0f–%.0f %@", rangeLow, rangeHigh, unit))
                    .foregroundStyle(palette.ink2)
                Spacer()
                Text(String(format: "%.0f %@", maxDomain, unit))
            }
            .font(DCFTypography.label)
            .monospacedDigit()
            .foregroundStyle(palette.ink3)
        }
    }
}

/// Thin segmented bar (`a-segbar`) for storage quota / usage telemetry.
struct AldrinSegmentedBar: View {
    let progress: Double
    let segmentCount: Int
    let palette: DCFPalette
    var warnThreshold: Double = 0.85

    var body: some View {
        let clamped = min(1, max(0, progress))
        let filled = Int((clamped * Double(segmentCount)).rounded(.up))
        let fillColor = clamped >= warnThreshold ? palette.warning : palette.signalMark

        HStack(spacing: 3) {
            ForEach(0..<segmentCount, id: \.self) { idx in
                Capsule()
                    .fill(idx < filled ? fillColor : palette.line)
                    .frame(height: 4)
            }
        }
    }
}

/// Interactive step/breakpoint ruler (`a-steps` + scrubbable timeline) for Trip Replay.
struct AldrinReplayRuler: View {
    let totalSteps: Int
    let currentIndex: Int
    let failureIndices: Set<Int>
    let palette: DCFPalette
    var onSelectStep: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let maxIdx = max(1, totalSteps - 1)
            let curFrac = CGFloat(currentIndex) / CGFloat(maxIdx)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.line)
                    .frame(height: 2)

                Capsule()
                    .fill(palette.signalMark)
                    .frame(width: max(4, geo.size.width * curFrac), height: 2.5)

                ForEach(Array(failureIndices.prefix(40)), id: \.self) { fIdx in
                    let fFrac = CGFloat(fIdx) / CGFloat(maxIdx)
                    Circle()
                        .fill(palette.danger)
                        .frame(width: 5, height: 5)
                        .position(x: geo.size.width * fFrac, y: geo.size.height / 2)
                }

                Circle()
                    .fill(palette.surface)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(palette.signalMark, lineWidth: 2.5))
                    .position(x: geo.size.width * curFrac, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frac = min(1, max(0, value.location.x / max(1, geo.size.width)))
                        let target = Int((frac * CGFloat(maxIdx)).rounded())
                        if target != currentIndex {
                            AldrinHaptics.tick()
                            onSelectStep(target)
                        }
                    }
            )
        }
        .frame(height: 28)
    }
}

/// Concentric 1px BLE discovery radar (`sceneDim` rings + rotating `signalMark` sweep) during adapter scan.
struct AldrinScanRadar: View {
    let isScanning: Bool
    let palette: DCFPalette

    @State private var rotation: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach([0.38, 0.68, 0.96], id: \.self) { scale in
                Circle()
                    .stroke(palette.sceneDim, lineWidth: 1)
                    .scaleEffect(scale)
            }

            if isScanning && !reduceMotion {
                Circle()
                    .trim(from: 0, to: 0.22)
                    .stroke(palette.signalMark, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(rotation))
                    .onAppear {
                        withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                            rotation = 360
                        }
                    }
            }

            AldrinPulseDot(
                color: isScanning ? palette.signalMark : palette.ink3,
                size: 8,
                isAnimating: isScanning
            )
        }
        .frame(width: 72, height: 72)
    }
}

/// Precise 1px architectural top-down Elantra N drawing (`a-veh` on `#050506` dark stage)
/// with engine-bay halo and floating callout tags (`Coolant`, `Oil`, `Voltage`, `Intake`).
struct AldrinVehicleStageCard: View {
    let vehicleName: String
    let coolantTemp: String
    let oilTemp: String
    let batteryVolts: String
    let intakeTemp: String
    let hasFault: Bool
    let isLive: Bool
    let palette: DCFPalette

    private var glowColor: Color { hasFault ? palette.danger : palette.signal }

    var body: some View {
        let primaryInk = Color(dcfString: "#f4f4f2")
        let dimInk = Color(dcfString: "#a4a4aa")

        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: DCFSpacing.md) {
                HStack(spacing: DCFSpacing.xs) {
                    AldrinPulseDot(color: glowColor, size: 7, isAnimating: isLive || hasFault)
                    Text(vehicleName)
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(primaryInk)
                    Spacer()
                }

                // 1px technical line drawing with centered chassis axis and one lit subject zone
                ZStack {
                    RadialGradient(
                        colors: [glowColor.opacity(hasFault ? 0.34 : 0.24), .clear],
                        center: UnitPoint(x: 0.36, y: 0.5),
                        startRadius: 8,
                        endRadius: 96
                    )

                    HStack(spacing: DCFSpacing.xs) {
                        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                            calloutTag(title: "Coolant", value: coolantTemp, highlighted: hasFault)
                            calloutTag(title: "Oil", value: oilTemp, highlighted: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VehiclePlanOutline(lineColor: Color(dcfString: "#ecf0f4").opacity(0.45), dimColor: Color(dcfString: "#ecf0f4").opacity(0.16), glowColor: glowColor)
                            .frame(width: 112, height: 68)

                        VStack(alignment: .trailing, spacing: DCFSpacing.xs) {
                            calloutTag(title: "Intake", value: intakeTemp, highlighted: false)
                            calloutTag(title: "12 V bus", value: batteryVolts, highlighted: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 126)

                HStack {
                    Text(hasFault ? "Diagnostic alert active" : (isLive ? "Tap to inspect live 3D vehicle" : "Tap to inspect 3D Elantra N"))
                        .font(DCFTypography.label)
                        .foregroundStyle(dimInk)
                    Spacer()
                }
            }
            .padding(DCFSpacing.cardPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RadialGradient(
                    colors: [Color(dcfString: "#1a1b1f"), Color(dcfString: "#050506"), .black],
                    center: .bottom,
                    startRadius: 12,
                    endRadius: 280
                ),
                in: RoundedRectangle(cornerRadius: DCFRadius.lg, style: .continuous)
            )

            Image(systemName: "arrow.up.right")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Color(dcfString: "#0b0b0c"))
                .frame(width: 36, height: 36)
                .background(Color(dcfString: "#f4f4f2"), in: Circle())
                .compositingGroup()
                .padding(DCFSpacing.md)
        }
    }

    private func calloutTag(title: String, value: String, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Circle()
                    .fill(highlighted ? glowColor : Color(dcfString: "#a4a4aa"))
                    .frame(width: 5, height: 5)
                Text(title)
                    .font(DCFTypography.label)
                    .foregroundStyle(Color(dcfString: "#a4a4aa"))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Text(value)
                .font(DCFTypography.appBody)
                .monospacedDigit()
                .foregroundStyle(Color(dcfString: "#f4f4f2"))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .aldrinNumericTransition()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: DCFRadius.xs, style: .continuous))
    }
}

private struct VehiclePlanOutline: View {
    let lineColor: Color
    let dimColor: Color
    let glowColor: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // Centerline dimension mark
            var axis = Path()
            axis.move(to: CGPoint(x: 4, y: h / 2))
            axis.addLine(to: CGPoint(x: w - 4, y: h / 2))
            ctx.stroke(axis, with: .color(dimColor), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            // Fastback sedan silhouette path (side-plan hybrid outline)
            let bodyRect = CGRect(x: w * 0.08, y: h * 0.16, width: w * 0.84, height: h * 0.68)
            let chassis = Path(roundedRect: bodyRect, cornerRadius: h * 0.28)
            ctx.stroke(chassis, with: .color(lineColor), lineWidth: 1.1)

            // Greenhouse / cabin glass outline
            let cabinRect = CGRect(x: w * 0.30, y: h * 0.26, width: w * 0.44, height: h * 0.48)
            let cabin = Path(roundedRect: cabinRect, cornerRadius: h * 0.16)
            ctx.stroke(cabin, with: .color(dimColor), lineWidth: 1)

            // Four wheels at corners
            let wheels = [
                CGRect(x: w * 0.17, y: h * 0.09, width: w * 0.17, height: h * 0.10),
                CGRect(x: w * 0.17, y: h * 0.81, width: w * 0.17, height: h * 0.10),
                CGRect(x: w * 0.68, y: h * 0.09, width: w * 0.17, height: h * 0.10),
                CGRect(x: w * 0.68, y: h * 0.81, width: w * 0.17, height: h * 0.10)
            ]
            for wheel in wheels {
                let p = Path(roundedRect: wheel, cornerRadius: 3)
                ctx.stroke(p, with: .color(lineColor), lineWidth: 1)
            }

            // Lit powertrain / engine block node (front bay)
            let engineNode = CGRect(x: w * 0.16, y: h * 0.37, width: w * 0.12, height: h * 0.26)
            let enginePath = Path(roundedRect: engineNode, cornerRadius: 4)
            ctx.fill(enginePath, with: .color(glowColor.opacity(0.28)))
            ctx.stroke(enginePath, with: .color(glowColor), lineWidth: 1.2)
        }
    }
}
