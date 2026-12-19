import SwiftUI
import StrandDesign
import StrandAnalytics

// Small drawings of what a setting does, for the Settings pages. Every value in them is an example.

// MARK: - Tiles

/// A setting as a grid of tiles, each showing what that choice looks like.
struct PreviewChoice<Value: Hashable, Preview: View>: View {
    let title: LocalizedStringKey
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var minTileWidth: CGFloat = 88
    var tileHeight: CGFloat = 76
    @ViewBuilder let preview: (Value) -> Preview

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text(title)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minTileWidth, maximum: 200),
                                         spacing: NoopMetrics.space2, alignment: .top)],
                      alignment: .leading, spacing: NoopMetrics.space3) {
                ForEach(options, id: \.value) { option in
                    tile(option.value, label: option.label)
                }
            }
        }
        .padding(.vertical, NoopMetrics.space2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ value: Value, label: String) -> some View {
        let selected = value == selection
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            if !selected { selection = value }
        } label: {
            VStack(spacing: NoopMetrics.space1) {
                preview(value)
                    .frame(maxWidth: .infinity)
                    .frame(height: tileHeight)
                    .background(StrandPalette.surfaceInset)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(selected ? StrandPalette.accent : StrandPalette.hairline,
                                                lineWidth: selected ? 2.5 : 1))
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(StrandPalette.surfaceRaised, StrandPalette.accent)
                                .font(StrandFont.glyph(18, weight: .semibold))
                                .offset(x: 5, y: 5)
                        }
                    }
                    .accessibilityHidden(true)
                Text(verbatim: label)
                    .font(StrandFont.footnote.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A tile that shows the same reading in one choice's format.
struct ValuePreview: View {
    let lines: [String]

    init(_ lines: String...) { self.lines = lines }

    var body: some View {
        VStack(spacing: NoopMetrics.spaceHalf) {
            ForEach(lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(StrandFont.headline)
                    .monospacedDigit()
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .padding(.horizontal, NoopMetrics.space2)
    }
}

// MARK: - Screens

/// Today in miniature.
struct MiniScreen: View {
    var accent: Color = StrandPalette.accent
    var chart: ChartStyle = StrandPalette.chartStyle
    var sky = true
    var cardOpacity = 1.0
    /// The older Today: a photo scene and a plain list.
    var classic = false

    var body: some View {
        ZStack {
            NoopVisualStyle.canvas
            if sky {
                if classic {
                    Color.clear.overlay { Image("sceneDay").resizable().scaledToFill() }.clipped()
                } else {
                    LiquidSkyStatic(hour: 12, settleStrength: 0.3)
                }
            }
            VStack(spacing: 5) {
                if classic {
                    ring(StrandPalette.recoveryGradient(chart), size: 24)
                    row
                    row
                } else {
                    HStack(spacing: 5) {
                        ring(StrandPalette.strainGradient(chart), size: 17)
                        ring(StrandPalette.recoveryGradient(chart), size: 24)
                        ring(Gradient(colors: [StrandPalette.sleepLight, StrandPalette.sleepDeep]), size: 17)
                    }
                    HStack(spacing: 4) {
                        card
                        card
                    }
                    Capsule().fill(accent).frame(width: 30, height: 6)
                }
            }
            .padding(8)
        }
    }

    private func ring(_ gradient: Gradient, size: CGFloat) -> some View {
        Circle()
            .trim(from: 0, to: 0.78)
            .stroke(AngularGradient(gradient: gradient, center: .center,
                                    startAngle: .zero, endAngle: .degrees(280)),
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: size, height: size)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(NoopVisualStyle.surface.opacity(cardOpacity))
            .frame(height: 18)
            .overlay(alignment: .leading) {
                Capsule().fill(NoopVisualStyle.tertiaryText.opacity(0.5))
                    .frame(width: 14, height: 3).padding(.leading, 5)
            }
    }

    private var row: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(NoopVisualStyle.surface.opacity(cardOpacity))
            .frame(height: 11)
    }
}

struct ThemePreview: View {
    let mode: AppearanceMode

    var body: some View {
        switch mode {
        case .light: MiniScreen().environment(\.colorScheme, .light)
        case .dark: MiniScreen().environment(\.colorScheme, .dark)
        case .system:
            MiniScreen().environment(\.colorScheme, .light)
                .overlay {
                    MiniScreen().environment(\.colorScheme, .dark)
                        .mask {
                            HStack(spacing: 0) {
                                Color.clear
                                Color.black
                            }
                        }
                }
        }
    }
}

struct PresetPreview: View {
    let preset: ThemePreset

    var body: some View {
        if let recipe = preset.recipe {
            MiniScreen(accent: recipe.accent.accent, chart: recipe.chart, sky: recipe.backdrop,
                       cardOpacity: Double(recipe.cardOpacity) / 100)
        }
    }
}

/// Two example cards over the background the wearer has chosen.
struct CardsPreview: View {
    let sky: Bool
    let skyBehindCards: Bool
    let customImage: Bool
    let cardOpacity: Double

    var body: some View {
        ZStack(alignment: .top) {
            NoopVisualStyle.canvas
            if customImage {
                BackgroundImageBackdrop()
            } else if sky {
                LiquidSkyStatic(settleStrength: skyBehindCards ? 0.78 : 1)
                    .frame(height: skyBehindCards ? nil : 84)
            }
            VStack(spacing: NoopMetrics.space2) {
                sample("Heart Rate", icon: "heart.fill", tint: NoopVisualStyle.iconRed,
                       value: String(localized: "\(62) bpm"))
                sample("HRV", icon: "waveform.path.ecg", tint: NoopVisualStyle.iconViolet, value: "58 ms")
            }
            .padding(NoopMetrics.space4)
        }
        .frame(height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
    }

    private func sample(_ title: LocalizedStringKey, icon: String, tint: Color, value: String) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(title).foregroundStyle(StrandPalette.textPrimary)
            Spacer(minLength: NoopMetrics.space2)
            Text(verbatim: value).monospacedDigit().foregroundStyle(StrandPalette.textPrimary)
        }
        .font(StrandFont.subhead.weight(.medium))
        .padding(.horizontal, NoopMetrics.space4)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(NoopPanelSurface(surfaceOpacity: cardOpacity))
    }
}

// MARK: - Colours and charts

struct AccentPreview: View {
    let color: Color

    var body: some View {
        VStack(spacing: NoopMetrics.space2) {
            Capsule().fill(color).frame(width: 52, height: 20)
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 9, height: 9)
                Capsule().fill(color.opacity(0.3)).frame(width: 34, height: 6)
            }
        }
    }
}

struct ChartColoursPreview: View {
    let style: ChartStyle

    var body: some View {
        VStack(spacing: NoopMetrics.space2) {
            ramp(StrandPalette.recoveryGradient(style))
            ramp(StrandPalette.strainGradient(style))
        }
        .padding(.horizontal, NoopMetrics.space4)
    }

    private func ramp(_ gradient: Gradient) -> some View {
        Capsule()
            .fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
            .frame(height: 12)
    }
}

/// One example night. `emphasis` fades every other stage.
struct SleepChartPreview: View {
    let style: SleepChartStyle
    var emphasis: SleepStage? = nil

    /// Stage and length, in share of the night.
    private static let night: [(stage: SleepStage, share: Double)] = [
        (.awake, 0.05), (.light, 0.12), (.deep, 0.17), (.light, 0.10), (.rem, 0.12),
        (.light, 0.10), (.deep, 0.10), (.light, 0.08), (.awake, 0.04), (.rem, 0.12),
    ]
    private static let lanes: [SleepStage] = [.awake, .rem, .light, .deep]

    var body: some View {
        Canvas { context, size in
            let laneHeight = size.height / CGFloat(Self.lanes.count)
            var x: CGFloat = 0
            for segment in Self.night {
                let width = size.width * segment.share
                let lane = CGFloat(Self.lanes.firstIndex(of: segment.stage) ?? 0)
                let top = lane * laneHeight
                let rect: CGRect
                let radius: CGFloat
                switch style {
                case .classic:
                    rect = CGRect(x: x, y: top + laneHeight * 0.18, width: max(3, width - 1), height: laneHeight * 0.64)
                    radius = 2.5
                case .filled, .garminFilled:
                    rect = CGRect(x: x, y: top, width: width + 0.5, height: size.height - top)
                    radius = 0
                case .ribbon:
                    rect = CGRect(x: x, y: top + laneHeight * 0.3, width: width + 1, height: laneHeight * 0.4)
                    radius = 2
                }
                let color = StrandPalette.sleepStageColor(segment.stage, palette: style.stagePalette)
                let faded = emphasis != nil && emphasis != segment.stage
                context.fill(Path(roundedRect: rect, cornerRadius: radius),
                             with: .color(color.opacity(faded ? 0.18 : 1)))
                x += width
            }
        }
        .padding(NoopMetrics.space3)
    }
}

struct TrendChartPreview: View {
    let style: TrendChartStyle

    private static let values: [Double] = [0.42, 0.60, 0.50, 0.74, 0.58, 0.82, 0.92]

    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.linearGradient(
                StrandPalette.recoveryGradient,
                startPoint: CGPoint(x: 0, y: size.height), endPoint: .zero)
            let step = size.width / CGFloat(Self.values.count)
            switch style {
            case .bar:
                for (index, value) in Self.values.enumerated() {
                    let height = size.height * value
                    let rect = CGRect(x: CGFloat(index) * step + step * 0.18, y: size.height - height,
                                      width: step * 0.64, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: shading)
                }
            case .line:
                let points = Self.values.enumerated().map {
                    CGPoint(x: (CGFloat($0.offset) + 0.5) * step, y: size.height * (1 - $0.element))
                }
                let line = Path { $0.addLines(points) }
                var area = line
                area.addLine(to: CGPoint(x: points[points.count - 1].x, y: size.height))
                area.addLine(to: CGPoint(x: points[0].x, y: size.height))
                area.closeSubpath()
                var faint = context
                faint.opacity = 0.18
                faint.fill(area, with: shading)
                context.stroke(line, with: shading, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .padding(NoopMetrics.space3)
    }
}

/// How much a minute counts towards Effort, from resting to maximum heart rate.
struct EffortCurvePreview: View {
    let exponential: Bool

    var body: some View {
        Canvas { context, size in
            let steps = 400
            var path = Path()
            for index in 0...steps {
                let x = Double(index) / Double(steps)
                let point = CGPoint(x: size.width * x, y: size.height * (1 - weight(x)))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .linearGradient(StrandPalette.strainGradient, startPoint: .zero,
                                                       endPoint: CGPoint(x: size.width, y: 0)),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .padding(NoopMetrics.space3)
    }

    /// Share of the top weight at `x`, a share of heart-rate reserve.
    private func weight(_ x: Double) -> Double {
        if exponential { return x * exp(StrainScorer.banisterBMen * (x - 1)) }
        return x < 0.5 ? 0 : min(5, (x * 10).rounded(.down) - 4) / 5
    }
}

// MARK: - Behaviour

/// Where a new day begins during an example night from 20:00 to 08:00, asleep from 22:30 to 06:30.
struct DayStartPreview: View {
    let atMidnight: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let start = width * (atMidnight ? 4.0 : 2.5) / 12
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    StrandPalette.textTertiary.opacity(0.22).frame(width: start)
                    StrandPalette.accent.opacity(0.22)
                }
                .clipShape(Capsule())
                .frame(height: 22)
                Capsule().fill(StrandPalette.sleepLight)
                    .frame(width: width * 8 / 12, height: 10)
                    .offset(x: width * 2.5 / 12)
                Capsule().fill(StrandPalette.accent)
                    .frame(width: 3, height: 34)
                    .offset(x: start - 1.5)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, NoopMetrics.space3)
    }
}

/// The tab bar after scrolling down.
struct TabBarPreview: View {
    let shrinks: Bool

    var body: some View {
        HStack(spacing: NoopMetrics.space4) {
            ForEach(0..<(shrinks ? 1 : 5), id: \.self) { index in
                Circle()
                    .fill(index == 0 ? StrandPalette.accent : StrandPalette.textTertiary.opacity(0.5))
                    .frame(width: 10, height: 10)
            }
        }
        .padding(NoopMetrics.space3)
        .background(StrandPalette.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(StrandPalette.hairline, lineWidth: 1))
        .frame(maxWidth: .infinity, alignment: shrinks ? .leading : .center)
        .padding(NoopMetrics.space3)
        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// An example of the card or notification a switch adds. Fades while the switch is off.
struct SampleCard<Extra: View>: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String
    let isOn: Bool
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        HStack(spacing: NoopMetrics.space3) {
            IconTile(symbol: icon, tint: tint)
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                HStack {
                    Text(verbatim: title)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer(minLength: NoopMetrics.space2)
                    Text(verbatim: value)
                        .monospacedDigit()
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                .font(StrandFont.subhead.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                extra()
            }
        }
        .padding(NoopMetrics.space3)
        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .saturation(isOn ? 1 : 0)
        .opacity(isOn ? 1 : 0.45)
        .accessibilityHidden(true)
    }
}

extension SampleCard where Extra == EmptyView {
    init(icon: String, tint: Color, title: String, value: String, isOn: Bool) {
        self.init(icon: icon, tint: tint, title: title, value: value, isOn: isOn) { EmptyView() }
    }
}

#if os(iOS)
/// The app icons on offer. Each alternate is an asset-catalog icon set that `project.yml` also declares.
enum AppIconChoice: String, CaseIterable {
    case standard = ""
    case sky = "AppIcon-Sky"
    case glass = "AppIcon-Glass"
    case sunset = "AppIcon-Sunset"
    case night = "AppIcon-Night"
    case navy = "AppIcon-Navy"

    /// The icon on the Home Screen now.
    @MainActor static var current: AppIconChoice {
        AppIconChoice(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .standard
    }

    var alternateName: String? { self == .standard ? nil : rawValue }

    /// An icon set cannot be drawn in a view, so each has a small image twin.
    var previewAsset: String { (alternateName ?? "AppIcon") + "Preview" }

    var label: String {
        switch self {
        case .standard: String(localized: "Default")
        case .sky: String(localized: "Sky")
        case .glass: String(localized: "Glass")
        case .sunset: String(localized: "Sunset")
        case .night: String(localized: "Night")
        case .navy: String(localized: "Navy")
        }
    }
}
#endif

// MARK: - Returning after a rebuild

/// Accent and chart colours rebuild the whole app (`.noopAccent`, `.chartStyle`), which would throw the
/// wearer out of Settings. The page leaves its name here first, and the shell reopens it.
@MainActor enum SettingsReturn {
    static var page: SettingsPage?
    /// The control that was tapped, so the page can scroll back to it.
    static var control: String?
}
