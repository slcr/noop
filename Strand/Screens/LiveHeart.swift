import SwiftUI
import StrandDesign

/// When the heart on screen beats. The strap sends each heartbeat's length a moment after it happened, so the
/// beats play back slightly late but with their real gaps. Without them the heart rate sets an even pace.
struct HeartRhythm {
    /// Start of the recent beats, newest first.
    private(set) var beats: [TimeInterval] = []
    private(set) var gap: TimeInterval = 1
    private var waiting: [TimeInterval] = []

    /// Enough for every ring still in sight at 220 bpm.
    static let kept = 8
    /// More than this and the playback would run behind the strap.
    static let mostWaiting = 4

    mutating func receive(_ intervals: [Int]) {
        waiting = Array((waiting + intervals.map { Double($0) / 1000 }).suffix(Self.mostWaiting))
    }

    mutating func advance(to now: TimeInterval, bpm: Int?) {
        guard let bpm, bpm > 0 else {
            self = HeartRhythm()
            return
        }
        // Off screen for a while: start again instead of racing through the missed beats.
        if beats.first.map({ abs(now - $0) > gap + 2 }) ?? true {
            beats = []
            beat(at: now, pace: 60 / Double(bpm))
        }
        while let last = beats.first, now >= last + gap {
            beat(at: last + gap, pace: 60 / Double(bpm))
        }
    }

    private mutating func beat(at time: TimeInterval, pace: TimeInterval) {
        beats = Array(([time] + beats).prefix(Self.kept))
        gap = pace
        while !waiting.isEmpty {
            let next = waiting.removeFirst()
            // A missed or doubled beat in the data is not a rhythm to show.
            if abs(next - pace) <= pace * 0.35 { gap = next; break }
        }
    }
}

/// True while a sheet covers the heart. It still shows through the sheet's edge, but need not redraw 60 times a second.
private struct LiveHeartCoveredKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var liveHeartCovered: Bool {
        get { self[LiveHeartCoveredKey.self] }
        set { self[LiveHeartCoveredKey.self] = newValue }
    }
}

/// A heart that beats with the wearer's own, sending out a ring per beat, with the heart rate inside it.
struct LiveHeart<Reading: View>: View {
    let bpm: Int?
    /// 1 to 5, or 0 below the first zone.
    let zone: Int
    /// The newest R-R packet and its number. A packet counts once, even when it equals the one before.
    let intervals: [Int]
    let packet: Int
    @ViewBuilder let reading: Reading

    static var size: CGFloat { 212 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @Environment(\.liveHeartCovered) private var covered
    @State private var visible = true
    @State private var playback = Playback()

    /// Not observed: only the frame loop reads it.
    private final class Playback { var rhythm = HeartRhythm() }

    var body: some View {
        ZStack {
            if #available(iOS 17, macOS 14, *) {
                if bpm == nil || motion.poseStill(reduceMotion) || !visible || covered {
                    heart(ages: [], gap: 1, time: 7)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                        let now = context.date.timeIntervalSinceReferenceDate
                        let rhythm = advanced(to: now)
                        heart(ages: rhythm.beats.map { Float(now - $0) }, gap: rhythm.gap,
                              // A shader float loses its fine steps when the clock runs into the millions.
                              time: now.truncatingRemainder(dividingBy: 3600))
                    }
                }
            } else {
                Image(systemName: "heart.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(LinearGradient(colors: ramp, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: Self.size)
            }
            // The widest part of a heart is above its middle.
            reading
                .foregroundStyle(ink)
                .offset(y: -Self.size * 0.07)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.size * 1.12)
        .modifier(TracksVisibility(visible: $visible))
        .onChangeCompat(of: packet) { _ in playback.rhythm.receive(intervals) }
        .allowsHitTesting(false)
    }

    private func advanced(to now: TimeInterval) -> HeartRhythm {
        playback.rhythm.advance(to: now, bpm: bpm)
        return playback.rhythm
    }

    @available(iOS 17, macOS 14, *)
    private func heart(ages: [Float], gap: TimeInterval, time: Double) -> some View {
        // The rings reach past the heart's own room and fade out there.
        let room: CGFloat = 1.9
        return GeometryReader { proxy in
            let height = Self.size * room
            Rectangle()
                .colorEffect(ShaderLibrary.liveHeart(
                    .float2(proxy.size.width / 2, height / 2 - Self.size * 0.03), .float(Self.size / 2),
                    .float(time), .float(gap), .floatArray(ages),
                    .color(ramp[0]), .color(ramp[1]), .color(ramp[2])))
                .frame(width: proxy.size.width, height: height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    /// Lit side, body and shaded side.
    private var ramp: [Color] {
        guard bpm != nil else {
            // Opaque: the shader draws solid colours.
            return [Color(light: "#F4F6FC", dark: "#7C87AE"), Color(light: "#DCE1EF", dark: "#4A5478"),
                    Color(light: "#C3CADF", dark: "#363F60")]
        }
        return LiveHeartColors.ramp(zone: zone)
    }

    private var ink: Color {
        bpm == nil ? StrandPalette.textSecondary : LiveHeartColors.ink(zone: zone)
    }
}

/// The heart's colours: coral at rest, then the hue of each heart rate zone.
enum LiveHeartColors {
    static func ramp(zone: Int) -> [Color] {
        switch zone {
        case 1:  return [Color(hex: "#8FD6FF"), Color(hex: "#2F8DFF"), Color(hex: "#1B4FE8")]
        case 2:  return [Color(hex: "#FFF58A"), Color(hex: "#FFD21A"), Color(hex: "#FFA800")]
        case 3:  return [Color(hex: "#FFE070"), Color(hex: "#FFA51F"), Color(hex: "#FF7112")]
        case 4:  return [Color(hex: "#FF9A7A"), Color(hex: "#FF3B40"), Color(hex: "#D8063F")]
        case 5:  return [Color(hex: "#E3A0FF"), Color(hex: "#9A48FA"), Color(hex: "#6A1FE0")]
        default: return [Color(hex: "#FFB59A"), Color(hex: "#FF5468"), Color(hex: "#F01E63")]
        }
    }

    /// White does not read on yellow and orange.
    static func ink(zone: Int) -> Color {
        zone == 2 || zone == 3 ? Color(hex: "#4A1D00") : .white
    }
}

/// The five zones side by side. The current one is filled as far as the heart rate has come through it.
struct LiveZoneStrip: View {
    let zone: Int
    let progress: Double

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            ForEach(1...5, id: \.self) { number in
                let colors = LiveHeartColors.ramp(zone: number)
                VStack(spacing: 5) {
                    Capsule()
                        .fill(colors[1].opacity(number < zone ? 0.55 : 0.18))
                        .overlay(alignment: .leading) {
                            if number == zone {
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill(LinearGradient(colors: [colors[1], colors[2]],
                                                             startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(8, proxy.size.width * min(1, max(0, progress))))
                                }
                            }
                        }
                        .frame(height: 8)
                    Group {
                        if number == zone {
                            Text("ZONE \(number)").foregroundStyle(StrandPalette.textPrimary)
                        } else {
                            Text(verbatim: "\(number)").foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                    .font(StrandFont.overline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.easeOut(duration: 0.6), value: progress)
    }
}

#if DEBUG
/// `--demo-screen live --demo-hr 62`: the Live screen fed by a made-up strap, with gaps that swing like a real rhythm.
struct LiveDemoHost: View {
    @EnvironmentObject private var live: LiveState

    static var bpm: Int? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--demo-hr"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }

    var body: some View {
        LiveView().task {
            guard let bpm = Self.bpm else { return }
            var beat = 0
            while !Task.isCancelled {
                live.connected = true
                live.bonded = true
                live.encryptedBond = true
                live.heartRate = bpm
                let gap = 60_000 / Double(bpm) * (1 + 0.12 * sin(Double(beat) * 1.3))
                live.setRRIntervals([Int(gap)])
                beat += 1
                try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000))
            }
        }
    }
}
#endif
