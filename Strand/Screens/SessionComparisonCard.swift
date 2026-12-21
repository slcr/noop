import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// A session against the few before it of the same sport: each metric is a track from the lowest to the
/// highest of them, with the earlier sessions as dots, their average as a tick, and this one in colour.
struct SessionComparisonCard: View {
    let result: SessionComparison.Result
    let distanceSystem: UnitSystem
    let effortScale: EffortScale

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Against your last \(result.sessions) sessions", overline: "Same sport")
            NoopCard(tint: StrandPalette.effortColor) {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(result.lines) { line($0) }
                    HStack(spacing: 14) {
                        key("This session", Circle().fill(StrandPalette.effortColor))
                        key("Earlier", Circle().fill(StrandPalette.textPrimary.opacity(0.28)))
                        key("Average", Capsule().fill(StrandPalette.textSecondary).frame(width: 2))
                    }
                }
            }
        }
    }

    private func line(_ line: SessionComparison.Line) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title(line.metric)).font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                Spacer(minLength: 8)
                Text("avg \(format(line.average, line.metric))")
                    .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textTertiary)
                Text(format(line.value, line.metric))
                    .font(StrandFont.number(18)).foregroundStyle(StrandPalette.textPrimary)
            }
            ComparisonTrack(line: line)
        }
        .accessibilityElement(children: .combine)
    }

    private func key(_ label: LocalizedStringKey, _ mark: some View) -> some View {
        HStack(spacing: 6) {
            mark.frame(width: 9, height: 9).accessibilityHidden(true)
            Text(label).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func title(_ metric: SessionComparison.Metric) -> LocalizedStringKey {
        switch metric {
        case .pace: return "Avg pace"
        case .speed: return "Avg speed"
        case .duration: return "Duration"
        case .averageHR: return "Avg HR"
        case .effort: return "Effort"
        }
    }

    private func format(_ value: Double, _ metric: SessionComparison.Metric) -> String {
        switch metric {
        case .pace: return UnitFormatter.paceFromSecPerKm(value, system: distanceSystem)
        case .speed: return UnitFormatter.speedFromKilometersPerHour(value, system: distanceSystem) ?? "–"
        case .duration: return ExerciseClock.hours(value)
        case .averageHR: return String(localized: "\(Int(value.rounded())) bpm")
        case .effort: return UnitFormatter.effortDisplay(value, scale: effortScale)
        }
    }
}

private struct ComparisonTrack: View {
    let line: SessionComparison.Line

    var body: some View {
        // Right is always more: a faster pace is a smaller number, so that track runs backwards.
        let sign = line.metric == .pace ? -1.0 : 1.0
        let all = (line.earlier + [line.value]).map { $0 * sign }
        let low = all.min() ?? 0, span = (all.max() ?? 0) - low
        Canvas { context, size in
            let mid = size.height / 2, inset: CGFloat = 7
            func x(_ value: Double) -> CGFloat {
                // Every session alike: the middle, not one end.
                let share = span > 0 ? (value * sign - low) / span : 0.5
                return inset + (size.width - 2 * inset) * share
            }
            func dot(_ value: Double, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x(value) - radius, y: mid - radius, width: 2 * radius, height: 2 * radius))
            }
            context.fill(Path(roundedRect: CGRect(x: 0, y: mid - 3, width: size.width, height: 6), cornerRadius: 3),
                         with: .color(StrandPalette.textPrimary.opacity(0.08)))
            for value in line.earlier {
                context.fill(dot(value, 4.5), with: .color(StrandPalette.textPrimary.opacity(0.28)))
            }
            context.fill(Path(roundedRect: CGRect(x: x(line.average) - 1, y: 0, width: 2, height: size.height),
                              cornerRadius: 1), with: .color(StrandPalette.textSecondary))
            let own = dot(line.value, 6.5)
            context.fill(own, with: .color(StrandPalette.effortColor))
            context.stroke(own, with: .color(NoopVisualStyle.canvas), lineWidth: 1.5)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}
