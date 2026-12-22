//  LiquidSky.swift
//  NOOP · Liquid design language
//
//  The time-of-day sky: a gradient that flows continuously through the day's
//  keyframes, a quiet starfield, and two subtle sheets of light. No objects,
//  no blur — clean and crisp, the atmosphere of the app's header.

import SwiftUI
import StrandDesign

struct LiquidSkyStop {
    let h: Double
    let top: Color, mid: Color, hor: Color
    let stars: Double, warm: Double
}

private func hx(_ hex: UInt32) -> Color {
    Color(.sRGB,
          red: Double((hex >> 16) & 0xff) / 255,
          green: Double((hex >> 8) & 0xff) / 255,
          blue: Double(hex & 0xff) / 255, opacity: 1)
}

/// The ten keyframes mirror the real app's day-cycle scenes (SceneHeroBackground),
/// as pure atmospheric gradients anchored to the Bevel dark canvas (#151A2B).
let liquidSkyKeys: [LiquidSkyStop] = [
    .init(h: 0,    top: hx(0x1B2752), mid: hx(0x1B2344), hor: hx(0x151A2B), stars: 0.20, warm: 0),
    .init(h: 5,    top: hx(0x242B5B), mid: hx(0x22264B), hor: hx(0x151A2B), stars: 0.12, warm: 0.15),
    .init(h: 6.5,  top: hx(0x3A2A56), mid: hx(0x2E2B52), hor: hx(0x151A2B), stars: 0.06, warm: 0.35),
    .init(h: 8.5,  top: hx(0x1D3B68), mid: hx(0x1E2E54), hor: hx(0x151A2B), stars: 0,    warm: 0.20),
    .init(h: 11,   top: hx(0x1B3C6E), mid: hx(0x1C2E54), hor: hx(0x151A2B), stars: 0,    warm: 0),
    .init(h: 14,   top: hx(0x1C3F72), mid: hx(0x1C2F56), hor: hx(0x151A2B), stars: 0,    warm: 0),
    .init(h: 17.5, top: hx(0x3A2C56), mid: hx(0x2A284E), hor: hx(0x151A2B), stars: 0,    warm: 0.40),
    .init(h: 19.5, top: hx(0x30295A), mid: hx(0x23244B), hor: hx(0x151A2B), stars: 0.05, warm: 0.15),
    .init(h: 22,   top: hx(0x1E2B58), mid: hx(0x1C2446), hor: hx(0x151A2B), stars: 0.16, warm: 0),
    .init(h: 24,   top: hx(0x1B2752), mid: hx(0x1B2344), hor: hx(0x151A2B), stars: 0.20, warm: 0),
]

/// Light appearance keeps the same time-of-day movement without beginning from the dark-only
/// keyframes above. Soft atmospheric top tones dissolve naturally into the #F8F8FC canvas.
private let liquidLightSkyKeys: [LiquidSkyStop] = [
    .init(h: 0,    top: hx(0xD6DCFA), mid: hx(0xE8ECFD), hor: hx(0xF8F8FC), stars: 0.03, warm: 0),
    .init(h: 5,    top: hx(0xDCE2FC), mid: hx(0xEFEBF9), hor: hx(0xF8F8FC), stars: 0.02, warm: 0.10),
    .init(h: 6.5,  top: hx(0xFADCE4), mid: hx(0xFDEEE8), hor: hx(0xF8F8FC), stars: 0,    warm: 0.30),
    .init(h: 8.5,  top: hx(0xFBE4D4), mid: hx(0xFDF3EC), hor: hx(0xF8F8FC), stars: 0,    warm: 0.20),
    .init(h: 11,   top: hx(0xCBE7FF), mid: hx(0xE6F4FF), hor: hx(0xF8F8FC), stars: 0,    warm: 0),
    .init(h: 14,   top: hx(0xC6E6FF), mid: hx(0xE4F3FF), hor: hx(0xF8F8FC), stars: 0,    warm: 0),
    .init(h: 17.5, top: hx(0xFCE0D6), mid: hx(0xFDEFF0), hor: hx(0xF8F8FC), stars: 0,    warm: 0.35),
    .init(h: 19.5, top: hx(0xDFD7FA), mid: hx(0xEFEAFC), hor: hx(0xF8F8FC), stars: 0.01, warm: 0.12),
    .init(h: 22,   top: hx(0xD4DCFA), mid: hx(0xE8ECFD), hor: hx(0xF8F8FC), stars: 0.03, warm: 0),
    .init(h: 24,   top: hx(0xD6DCFA), mid: hx(0xE8ECFD), hor: hx(0xF8F8FC), stars: 0.03, warm: 0),
]

private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
private func lerpColor(_ a: Color, _ b: Color, _ t: Double) -> Color {
    let x = a.liquidComponents(), y = b.liquidComponents()
    return Color(.sRGB, red: lerp(x.r, y.r, t), green: lerp(x.g, y.g, t), blue: lerp(x.b, y.b, t), opacity: 1)
}

func liquidSkyAt(_ hour: Double, light: Bool = false) -> (top: Color, mid: Color, hor: Color, stars: Double, warm: Double) {
    let keys = light ? liquidLightSkyKeys : liquidSkyKeys
    var i = 0
    while i < keys.count - 2 && keys[i + 1].h <= hour { i += 1 }
    let a = keys[i], b = keys[i + 1]
    let t = max(0, min(1, (hour - a.h) / (b.h - a.h)))
    return (lerpColor(a.top, b.top, t), lerpColor(a.mid, b.mid, t), lerpColor(a.hor, b.hor, t),
            lerp(a.stars, b.stars, t), lerp(a.warm, b.warm, t))
}

/// A precomputed quiet star field (positions fixed; only the count that render
/// depends on how starry the hour is).
private struct LiquidStar { let x, y, z, ph, sp: Double }
private let liquidStars: [LiquidStar] = (0..<70).map { _ in
    LiquidStar(x: .random(in: 0...1), y: .random(in: 0...0.78), z: .random(in: 0...1),
               ph: .random(in: 0..<7), sp: 0.2 + .random(in: 0..<0.5))
}

/// A star's opacity: the hour's star amount times its depth-scaled base (nearer is brighter) plus its twinkle
/// (0...1, a sharp flare). Both renders draw with it.
func liquidStarOpacity(stars: Double, depth: Double, twinkle: Double) -> Double {
    stars * (0.04 + depth * 0.16 + twinkle * 0.28)
}

/// Below this opacity a star is not drawn at all.
let liquidStarMinOpacity = 0.02

/// Whether any star can be drawn at this star amount: the nearest star at the peak of its twinkle reaches
/// `liquidStarMinOpacity`. Below that the star pass draws nothing, and the sky's frame loop, which exists for the
/// twinkle, has nothing to animate.
func liquidSkyHasVisibleStars(_ stars: Double) -> Bool {
    liquidStarOpacity(stars: stars, depth: 1, twinkle: 1) >= liquidStarMinOpacity
}

/// The most a star can change a pixel of this sky, in 8-bit levels: white at the nearest star's peak opacity over
/// the sky's top colour (its darkest band, where white shows most), through that colour's darkest channel.
///
/// Drawn is not the same as seen. On the dark sky a star at the 0.02 drawing floor already lifts its pixel ~4.6
/// levels, but the light sky is near-white: its brightest star, at midnight, lifts a pixel ~1.3 levels.
func liquidStarPeakLift(hour: Double, light: Bool) -> Double {
    let sky = liquidSkyAt(hour, light: light)
    let c = sky.top.liquidComponents()
    return liquidStarOpacity(stars: sky.stars, depth: 1, twinkle: 1) * (1 - min(c.r, c.g, c.b)) * 255
}

/// A twinkle that moves no pixel by this many levels is not worth a frame. Measured on Today in light appearance at
/// 03:00 (iPhone 17 Pro simulator): over 5 s of twinkling, 34 pixels of the upper sky changed, each by 1 level.
let liquidStarMinLift = 2.0

struct LiquidSky: View {
    /// How fully the sky dissolves into the canvas at the bottom (1 = the default seamless fade; <1 holds
    /// the atmosphere so the sky still reads under a full-height "sky behind cards" backdrop).
    var settleStrength: Double = 1
    var ready: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    var body: some View {
        // Keep both layers on the same local clock even if no readings arrive.
        TimelineView(.everyMinute) { tick in
            let time = Calendar.current.dateComponents([.hour, .minute], from: tick.date)
            sky(hour: Double(time.hour ?? 0) + Double(time.minute ?? 0) / 60)
        }
    }

    private func sky(hour h: Double) -> some View {
        // The sky must dissolve into the SAME canvas colour the body uses (theme-aware surfaceBase),
        // so there is no hard seam where the sky meets the page — light mode made this glaring.
        let dark = scheme == .dark
        let settle = Color(.sRGB,
                           red: dark ? 21.0 / 255.0 : 248.0 / 255.0,
                           green: dark ? 26.0 / 255.0 : 248.0 / 255.0,
                           blue: dark ? 43.0 / 255.0 : 252.0 / 255.0,
                           opacity: 1)
        let poseStill = !ready || scenePhase != .active || motion.poseStill(reduceMotion)
        return ZStack {
            if Self.pausesFrames(hour: h, light: !dark, poseStill: poseStill) {
                // One frame, with no timeline behind it: the breath sits at mid-cycle (`now` 0). A timeline built
                // with `paused: true` is not the same thing. Measured on Today with the stars gone, it made the
                // render server busier, not quieter: 46 CPU-seconds a minute against 22 while the loop animated
                // the sky at 20 fps.
                Canvas { ctx, size in
                    render(ctx, size, hour: h, now: 0, settle: settle, light: !dark)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                    let now = liquidSeconds(tl.date)
                    Canvas { ctx, size in
                        render(ctx, size, hour: h, now: now, settle: settle, light: !dark)
                    }
                }
            }
            OrbitSky(hour: h, ready: ready)
            AtmosphericGrainOverlay()
        }
    }

    /// Whether the sky is drawn as one still frame instead of by the 20 fps loop: motion is unwanted, or
    /// nothing in the picture can visibly move.
    ///
    /// The loop exists for the stars' twinkle. The one other time-varying layer, the slow breath of light,
    /// moves no pixel by more than 2 of 255 levels in light appearance and 5 in dark over its whole ~29 s
    /// cycle (iPhone 17 Pro simulator, Today, five screenshots 7 s apart). So whenever no star is bright enough to be drawn (dark
    /// appearance ~7:07–19:10, light ~5:25–20:51), the loop redrew an unchanging sky 20 times a second. The
    /// still frame is redrawn whenever the hour passed in changes, and the loop comes back with the stars.
    ///
    /// In light appearance it does not come back at all: a white star on the near-white sky never lifts a pixel by
    /// `liquidStarMinLift` levels (see `liquidStarPeakLift`), yet its 20 fps twinkle cost the render server ~18
    /// CPU-seconds a minute on Today at night. The still frame keeps drawing those stars, unmoving. Dark
    /// appearance is unchanged: there a drawable star always lifts its pixel more than that.
    static func pausesFrames(hour: Double, light: Bool, poseStill: Bool) -> Bool {
        poseStill || !liquidSkyHasVisibleStars(liquidSkyAt(hour, light: light).stars)
            || liquidStarPeakLift(hour: hour, light: light) < liquidStarMinLift
    }

    private func render(_ base: GraphicsContext, _ size: CGSize, hour: Double, now: Double,
                        settle: Color, light: Bool) {
        let S = liquidSkyAt(hour, light: light)
        let w = size.width, h = size.height
        let ctx = base
        // the gradient IS the scene
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: S.top, location: 0),
                    .init(color: S.mid, location: 0.48),
                    .init(color: S.hor, location: 0.92)]),
                                       startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
        // One quiet centered atmospheric lift behind the header & rings (replaces the old side blobs).
        let glowCenter = CGPoint(x: w * 0.5, y: h * 0.18)
        let glowColor: Color = {
            if S.warm > 0.05 {
                return light ? hx(0xFFD6B8).opacity(0.24 * S.warm) : hx(0xFFA876).opacity(0.14 * S.warm)
            }
            return light ? Color.white.opacity(0.32) : hx(0x6E8CFF).opacity(0.13)
        }()
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h * 0.85)),
                 with: .radialGradient(Gradient(colors: [glowColor, .clear]),
                                       center: glowCenter, startRadius: 0, endRadius: max(w, h) * 0.62))
        // slow breath of light low in the sky
        let breathe = 0.5 + 0.5 * sin(now * 0.22)
        ctx.fill(Path(CGRect(x: 0, y: h * 0.45, width: w, height: h * 0.55)),
                 with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity((light ? 0.04 : 0.03) + breathe * 0.02)]),
                                       startPoint: CGPoint(x: 0, y: h * 0.45), endPoint: CGPoint(x: 0, y: h)))
        // stars
        if liquidSkyHasVisibleStars(S.stars) {
            for s in liquidStars {
                let tw = pow(max(0, sin(s.ph + now * s.sp)), 6)
                let o = liquidStarOpacity(stars: S.stars, depth: s.z, twinkle: tw)
                if o < liquidStarMinOpacity { continue }
                let sz = 0.6 + s.z * 0.8
                ctx.fill(Path(CGRect(x: s.x * w, y: s.y * h, width: sz, height: sz)), with: .color(.white.opacity(o)))
            }
        }
        // Settle into the page: a long fade to the theme's surfaceBase over the lower half so the sky
        // dissolves seamlessly into the body — no hard cut (the light-mode dark→white slam is gone).
        ctx.fill(Path(CGRect(x: 0, y: h * 0.45, width: w, height: h * 0.55)),
                 with: .linearGradient(Gradient(colors: [settle.opacity(0), settle.opacity(settleStrength)]),
                                       startPoint: CGPoint(x: 0, y: h * 0.45), endPoint: CGPoint(x: 0, y: h)))
    }
}

/// A subtle full-bleed time-of-day sky for any `ScreenScaffold.topBackground`, so the liquid
/// atmosphere carries across EVERY tab. Same live sky as Today at a modest header height, so the
/// charts/cards below sit on the dark canvas — the redesign's "the options change, not the page"
/// feel. Non-interactive + accessibility-hidden (pure decoration).
///
/// Honours the SAME two Appearance gates as Today and the metric-detail screens, so every scaffold
/// that passes this reads them for free (Trends / Sleep / More / the hub screens previously ignored
/// both — the sky stayed a fixed band there while Today filled the viewport):
/// - "Day-cycle background" OFF renders nothing, leaving the scaffold's plain `surfaceBase` canvas
///   (the same visual as passing no topBackground at all).
/// - "Sky behind cards" ON fills the scaffold's whole backdrop (the ZStack already spans the scroll
///   view; only this frame capped it) with the held-atmosphere settle, so the Card-transparency
///   setting reveals the sky under every card — the LiquidTodayView treatment.
/// A real View (not a one-shot read) so @AppStorage keeps it reactive: toggling either setting
/// updates every mounted tab in place.
struct LiquidScaffoldSky: View {
    var height: CGFloat = 240
    @AppStorage(SceneBackgroundPrefs.enabledKey) private var showDayCycleBackground = true
    @AppStorage(SkyBehindCardsPrefs.enabledKey) private var skyBehindCards = true
    // The custom-background store (#custom-background). A custom image OVERRIDES the sky and always fills
    // the viewport, so every scaffold that passes `liquidScaffoldSky()` reads the SAME cached image and
    // draws it identically — seamless across tabs including More.
    @ObservedObject private var backgroundStore = BackgroundImageStore.shared

    var body: some View {
        if backgroundStore.isActive {
            BackgroundImageBackdrop()
        } else if showDayCycleBackground {
            LiquidSkyStatic(hour: nil, settleStrength: skyBehindCards ? 0.78 : 1)
                .frame(maxWidth: .infinity, maxHeight: skyBehindCards ? .infinity : nil)
                .frame(height: skyBehindCards ? nil : height, alignment: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

func liquidScaffoldSky(height: CGFloat = 240) -> AnyView {
    AnyView(LiquidScaffoldSky(height: height))
}

/// A STATIC time-of-day sky, rendered ONCE (no TimelineView → CoreAnimation caches it as a stable layer,
/// zero per-frame cost) for the scaffold backgrounds on the chart-heavy tabs. An always-animating Canvas
/// behind the charts stole frame headroom and caused stutter (2026-07-02); this is the same look
/// minus the twinkle/breath, matching the classic app's static scene image for scroll perf.
struct LiquidSkyStatic: View {
    var hour: Double?
    /// See `LiquidSky.settleStrength` — 1 = default seamless fade; <1 holds the atmosphere for the
    /// full-height "sky behind cards" backdrop.
    var settleStrength: Double = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let h = hour ?? liveHour()
        let dark = scheme == .dark
        let settle = Color(.sRGB,
                           red: dark ? 21.0 / 255.0 : 248.0 / 255.0,
                           green: dark ? 26.0 / 255.0 : 248.0 / 255.0,
                           blue: dark ? 43.0 / 255.0 : 252.0 / 255.0,
                           opacity: 1)
        ZStack {
            Canvas { ctx, size in
                let S = liquidSkyAt(h, light: !dark)
                let w = size.width, hh = size.height
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: hh)),
                         with: .linearGradient(Gradient(stops: [
                            .init(color: S.top, location: 0),
                            .init(color: S.mid, location: 0.48),
                            .init(color: S.hor, location: 0.92)]),
                                               startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: hh)))
                let glowColor: Color = {
                    if S.warm > 0.05 {
                        return !dark ? hx(0xFFD6B8).opacity(0.24 * S.warm) : hx(0xFFA876).opacity(0.14 * S.warm)
                    }
                    return !dark ? Color.white.opacity(0.32) : hx(0x6E8CFF).opacity(0.13)
                }()
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: hh * 0.85)),
                         with: .radialGradient(Gradient(colors: [glowColor, .clear]),
                                               center: CGPoint(x: w * 0.5, y: hh * 0.18),
                                               startRadius: 0, endRadius: max(w, hh) * 0.62))
                if liquidSkyHasVisibleStars(S.stars) {
                    for s in liquidStars {
                        let o = liquidStarOpacity(stars: S.stars, depth: s.z, twinkle: 0)
                        if o < liquidStarMinOpacity { continue }
                        let sz = 0.6 + s.z * 0.8
                        ctx.fill(Path(CGRect(x: s.x * w, y: s.y * hh, width: sz, height: sz)),
                                 with: .color(.white.opacity(o)))
                    }
                }
                ctx.fill(Path(CGRect(x: 0, y: hh * 0.45, width: w, height: hh * 0.55)),
                         with: .linearGradient(Gradient(colors: [settle.opacity(0), settle.opacity(settleStrength)]),
                                               startPoint: CGPoint(x: 0, y: hh * 0.45), endPoint: CGPoint(x: 0, y: hh)))
            }
            // The lights of Today, held still, so every tab opens under the same sky.
            OrbitSky(hour: h, ready: false)
            AtmosphericGrainOverlay()
        }
    }

    private func liveHour() -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }
}
