import WidgetKit
import SwiftUI
import ActivityKit
import StrandDesign

/// Live Activity for an active live-HR session — shown on the Lock Screen and in the Dynamic Island.
///
/// Uses the system's native translucent Lock Screen surface (Liquid Glass on modern iOS) instead of
/// an opaque background tint so the banner blends naturally with the wallpaper.
struct NOOPLiveActivity: Widget {
    /// The heart rate to draw: none once iOS has marked the banner stale. Each push is fresh for 30 s
    /// (`LiveActivityController.staleAfter`) and NOOP re-pushes a steady number well inside that, so a stale banner
    /// means the readings stopped — the strap off the wrist, or out of reach — even while NOOP itself is asleep and
    /// cannot say so: iOS redraws the banner at the stale date on its own.
    static func shownBpm(_ context: ActivityViewContext<NOOPActivityAttributes>) -> Int? {
        context.isStale ? nil : context.state.bpm
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NOOPActivityAttributes.self) { context in
            NOOPLockScreenBanner(context: context)
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let liveBpm = Self.shownBpm(context)
            let accent = liveZoneAccent(zone: context.state.zone, isLive: liveBpm != nil)
            let sparkline = context.state.sparkline ?? []
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(liveBpm != nil ? accent : .secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(liveBpm.map(String.init) ?? "–")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("bpm")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if liveBpm != nil, let z = context.state.zone, z >= 1 {
                            ZoneBadge(zone: z, accent: accent)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 8) {
                        if let r = context.state.recovery {
                            LiveScoreRing(
                                progress: Double(r) / 100.0,
                                valueText: "\(r)",
                                label: context.attributes.chargeLabel ?? "Charge",
                                tint: StrandPalette.recoveryColor(Double(r)),
                                size: 30
                            )
                        }
                        if let e = context.state.effort {
                            LiveScoreRing(
                                progress: Double(e) / 100.0,
                                valueText: context.state.effortDisplay ?? "\(e)",
                                label: context.attributes.effortLabel ?? "Effort",
                                tint: StrandPalette.effortColor,
                                size: 30
                            )
                        }
                        if context.state.recovery == nil && context.state.effort == nil,
                           let pct = context.state.batteryPct {
                            StrapBatteryBadge(pct: pct, charging: context.state.charging == true)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        LiveHRSparklineView(
                            values: sparkline,
                            restingHr: context.state.restingHr,
                            accent: accent,
                            isLive: liveBpm != nil,
                            isDimmed: false
                        )
                        .frame(height: 34)

                        HStack(spacing: 10) {
                            if let lo = sparkline.min(), let hi = sparkline.max(), hi > lo {
                                Text("↓\(lo)  ↑\(hi)")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else if let rhr = context.state.restingHr {
                                Text("RHR \(rhr)")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(context.attributes.title)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let hrv = context.state.hrv {
                                Text("HRV \(hrv)")
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            if (context.state.recovery != nil || context.state.effort != nil),
                               let pct = context.state.batteryPct {
                                StrapBatteryBadge(pct: pct, charging: context.state.charging == true)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: "heart.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(liveBpm != nil ? accent : .secondary)
            } compactTrailing: {
                Text(liveBpm.map(String.init) ?? "–")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(
                        (liveBpm != nil && (context.state.zone ?? 0) >= 3) ? accent : .primary
                    )
            } minimal: {
                if let bpm = liveBpm {
                    Text("\(bpm)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .minimumScaleFactor(0.7)
                } else {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Lock Screen Banner

/// Native translucent Lock Screen banner for live heart rate, recent sparkline, HR zone,
/// strap battery, and daily Charge / Effort rings.
private struct NOOPLockScreenBanner: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let context: ActivityViewContext<NOOPActivityAttributes>

    private var shownBpm: Int? { NOOPLiveActivity.shownBpm(context) }
    private var isLive: Bool { shownBpm != nil }
    private var accent: Color { liveZoneAccent(zone: context.state.zone, isLive: isLive) }
    private var sparkline: [Int] { context.state.sparkline ?? [] }
    private var hasRings: Bool { context.state.recovery != nil || context.state.effort != nil }

    private var sparklineBounds: (min: Int, max: Int)? {
        guard let lo = sparkline.min(), let hi = sparkline.max(), hi > lo else { return nil }
        return (lo, hi)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            mainRow
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            ZStack {
                if isLive && !isLuminanceReduced {
                    Circle()
                        .fill(accent.opacity(0.32))
                        .frame(width: 11, height: 11)
                }
                Circle()
                    .fill(isLive ? accent : Color.secondary.opacity(0.5))
                    .frame(width: 6, height: 6)
            }

            Text(context.attributes.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.78))
                .lineLimit(1)

            if isLive, let z = context.state.zone, z >= 1 {
                ZoneBadge(zone: z, accent: accent)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if let hrv = context.state.hrv {
                    Text("HRV \(hrv)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.78))
                }
                if let pct = context.state.batteryPct {
                    StrapBatteryBadge(pct: pct, charging: context.state.charging == true)
                }
            }
        }
    }

    private var mainRow: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isLive ? accent : .secondary)
                    Text(shownBpm.map(String.init) ?? "–")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("bpm")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.75))
                }

                if let bounds = sparklineBounds {
                    HStack(spacing: 6) {
                        Text("↓\(bounds.min)")
                        Text("↑\(bounds.max)")
                    }
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.72))
                } else if let rhr = context.state.restingHr {
                    Text("RHR \(rhr)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.72))
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            LiveHRSparklineView(
                values: sparkline,
                restingHr: context.state.restingHr,
                accent: accent,
                isLive: isLive,
                isDimmed: isLuminanceReduced
            )
            .frame(maxWidth: .infinity)
            .frame(height: 44)

            if hasRings {
                HStack(spacing: 10) {
                    if let r = context.state.recovery {
                        LiveScoreRing(
                            progress: Double(r) / 100.0,
                            valueText: "\(r)",
                            label: context.attributes.chargeLabel ?? "Charge",
                            tint: StrandPalette.recoveryColor(Double(r)),
                            size: 36
                        )
                    }
                    if let e = context.state.effort {
                        LiveScoreRing(
                            progress: Double(e) / 100.0,
                            valueText: context.state.effortDisplay ?? "\(e)",
                            label: context.attributes.effortLabel ?? "Effort",
                            tint: StrandPalette.effortColor,
                            size: 36
                        )
                    }
                }
                .fixedSize()
            }
        }
    }
}

// MARK: - Subcomponents

/// Accent color reflecting the current HR zone (warm coral at rest, then cool→hot across Zones 1–5).
private func liveZoneAccent(zone: Int?, isLive: Bool) -> Color {
    guard isLive else { return .secondary }
    switch zone ?? 0 {
    case 1: return StrandPalette.zone1
    case 2: return StrandPalette.statusPositive
    case 3: return StrandPalette.zone3
    case 4: return StrandPalette.zone4
    case 5: return StrandPalette.statusCritical
    default: return StrandPalette.liquidHeart
    }
}

/// Compact capsule showing the current HR zone (`Z1`–`Z5`).
private struct ZoneBadge: View {
    let zone: Int
    let accent: Color

    var body: some View {
        Text("Z\(zone)")
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(accent.opacity(0.18), in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 0.75))
    }
}

/// Compact strap battery readout with charging bolt or dynamic battery level glyph.
private struct StrapBatteryBadge: View {
    let pct: Int
    let charging: Bool

    private var iconName: String {
        if charging { return "bolt.fill" }
        switch pct {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private var iconColor: Color {
        if charging { return StrandPalette.statusPositive }
        if pct <= 10 { return StrandPalette.statusCritical }
        if pct <= 20 { return StrandPalette.statusWarning }
        return .primary.opacity(0.78)
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(iconColor)
            Text("\(pct)%")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pct <= 10 && !charging ? StrandPalette.statusCritical : .primary.opacity(0.78))
        }
    }
}

/// Compact circular progress ring for Charge and Effort on the Lock Screen and Dynamic Island.
private struct LiveScoreRing: View {
    let progress: Double
    let valueText: String
    let label: String
    let tint: Color
    let size: CGFloat

    private var clamped: Double { min(max(progress, 0.04), 1.0) }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.14), lineWidth: 3.2)
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(valueText)
                    .font(.system(size: size * 0.31, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 3)
            }
            .frame(width: size, height: size)

            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// Smooth live heart-rate sparkline with soft area gradient, optional resting-HR reference,
/// and a glowing endpoint dot. Gracefully renders a subtle baseline with 0 or 1 samples.
private struct LiveHRSparklineView: View {
    let values: [Int]
    let restingHr: Int?
    let accent: Color
    let isLive: Bool
    let isDimmed: Bool

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            let pts = normalizedPoints(in: rect)

            ZStack {
                if let rhrY = restingLineY(in: rect) {
                    Path { p in
                        p.move(to: CGPoint(x: 2, y: rhrY))
                        p.addLine(to: CGPoint(x: rect.width - 2, y: rhrY))
                    }
                    .stroke(
                        Color.primary.opacity(0.16),
                        style: StrokeStyle(lineWidth: 0.75, dash: [3, 3])
                    )
                }

                if pts.count >= 2 {
                    smoothAreaPath(pts, maxY: rect.height)
                        .fill(
                            LinearGradient(
                                colors: [
                                    accent.opacity(isDimmed ? 0.10 : (isLive ? 0.28 : 0.10)),
                                    accent.opacity(0.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    smoothLinePath(pts)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    (isLive ? accent : Color.secondary).opacity(0.45),
                                    isLive ? accent : Color.secondary.opacity(0.6)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                        )

                    if let last = pts.last, isLive {
                        liveBeacon(at: last)
                    }
                } else {
                    Path { p in
                        let midY = rect.height / 2
                        p.move(to: CGPoint(x: 4, y: midY))
                        p.addLine(to: CGPoint(x: max(4, rect.width - 6), y: midY))
                    }
                    .stroke(
                        (isLive ? accent : Color.secondary).opacity(0.24),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4])
                    )

                    if isLive, !values.isEmpty {
                        liveBeacon(at: CGPoint(x: max(6, rect.width - 6), y: rect.height / 2))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func liveBeacon(at point: CGPoint) -> some View {
        Group {
            if !isDimmed {
                Circle()
                    .fill(accent.opacity(0.30))
                    .frame(width: 12, height: 12)
            }
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
        }
        .position(point)
    }

    private func normalizedPoints(in rect: CGRect) -> [CGPoint] {
        guard !values.isEmpty, rect.width > 8, rect.height > 8 else { return [] }
        let padX: CGFloat = 6
        let padY: CGFloat = 6
        let usableW = rect.width - padX * 2
        let usableH = rect.height - padY * 2
        guard let lo = values.min(), let hi = values.max() else { return [] }
        let span = max(Double(hi - lo), 4.0) // prevent tiny 1-bpm jitter from looking like a cliff
        let mid = Double(lo + hi) / 2.0
        let minVal = mid - span / 2.0

        if values.count == 1 {
            return [CGPoint(x: rect.width - padX, y: rect.height / 2)]
        }
        return values.enumerated().map { idx, val in
            let x = padX + CGFloat(idx) / CGFloat(values.count - 1) * usableW
            let frac = (Double(val) - minVal) / span
            let y = padY + (1.0 - CGFloat(frac)) * usableH
            return CGPoint(x: x, y: y)
        }
    }

    private func restingLineY(in rect: CGRect) -> CGFloat? {
        guard let rhr = restingHr, values.count >= 2,
              let lo = values.min(), let hi = values.max(),
              rhr >= lo && rhr <= hi else { return nil }
        let padY: CGFloat = 6
        let usableH = rect.height - padY * 2
        let span = max(Double(hi - lo), 4.0)
        let mid = Double(lo + hi) / 2.0
        let minVal = mid - span / 2.0
        let frac = (Double(rhr) - minVal) / span
        return padY + (1.0 - CGFloat(frac)) * usableH
    }

    private func smoothLinePath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if pts.count == 2 {
            path.addLine(to: pts[1])
            return path
        }
        for i in 1..<pts.count {
            let prev = pts[i - 1]
            let curr = pts[i]
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            if i == 1 {
                path.addLine(to: mid)
            } else {
                path.addQuadCurve(to: mid, control: prev)
            }
        }
        if let last = pts.last {
            path.addLine(to: last)
        }
        return path
    }

    private func smoothAreaPath(_ pts: [CGPoint], maxY: CGFloat) -> Path {
        var path = smoothLinePath(pts)
        guard let first = pts.first, let last = pts.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: maxY))
        path.addLine(to: CGPoint(x: first.x, y: maxY))
        path.closeSubpath()
        return path
    }
}
