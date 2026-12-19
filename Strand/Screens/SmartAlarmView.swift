import SwiftUI
import StrandDesign
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Smart alarm (#207) — the iOS/macOS surface.
///
/// One wake schedule drives everything here: the iPhone's loud AlarmKit alarm (iOS 26+, `PhoneWakeAlarm`),
/// the strap's silent firmware buzz, and the evening wind-down reminder. Without AlarmKit a sideloaded app
/// can't sound a wake through silent mode (that needs the critical-alert entitlement), and the screen says
/// so in one line rather than promising an alarm it can't keep.
struct SmartAlarmView: View {
    // #766: this is now the ONE alarm surface. The strap's silent firmware wake-alarm used to live in a
    // separate card over in Automations, which let users conflate it with the wind-down reminder; it's
    // moved here so every wake/wind-down control sits together. Needs the model (to arm/disarm the strap
    // alarm over BLE) and the behavior store (the alarm's persisted on/time/weekdays).
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var behavior: BehaviorStore

    @State private var windDownOn = WindDownNudge.isEnabled
    /// Shown when the user flips the nudge on but notifications are denied at the OS level — the reminder
    /// can never fire, so we revert the switch and point them to Settings instead of failing silently.
    @State private var showNotifDeniedAlert = false
    // One wake schedule for the whole screen: the base time is `behavior.smartAlarmMinutes` (mirrored into
    // `WindDownNudge`), and these per-day overrides (PR#554) are read by both the strap alarm (#1864) and the
    // reminder. `perDayOn` reflects whether ANY override is set; `overrides` mirrors the store so the
    // pickers stay in sync.
    @State private var perDayOn = WindDownNudge.hasPerDayOverrides
    @State private var overrides: [Int: Int] = WindDownNudge.perDayWakeOverrides

    // #34: consecutive times the strap reported back a DIFFERENT alarm time than we sent (set in
    // FrameRouter). ≥2 = the strap is persistently refusing the alarm (a corrupted clock/alarm register),
    // which the strapRejectedCard surfaces with reset guidance. @AppStorage so it updates live.
    @AppStorage("alarm.rejectStreak") private var alarmRejectStreak = 0
    /// The iPhone's own AlarmKit wake alarm (iOS 26+). Written by `PhoneWakeAlarm` only once the alarm is
    /// actually scheduled, so the switch never shows on for an alarm the system refused.
    @AppStorage(PhoneWakeAlarm.enabledKey) private var phoneAlarmStored = false
    @State private var phoneAlarmBusy = false
    @State private var showAlarmDeniedAlert = false
    /// Calendar weekday numbers laid out Monday-first (Mon…Sun → 2,3,4,5,6,7,1), matching AutomationsView.
    private static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        // #766: one alarm surface. Kept deliberately short (2026-12-19): one glance at the hero says when
        // you wake, and each card below is a row of plain controls rather than a paragraph per switch.
        ScreenScaffold(title: "Alarms") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                windowHero
                wakeScheduleCard
                alarmsCard
                strapRejectedCard   // #34: only shows when the strap keeps refusing the alarm
                windDownCard
            }
        }
        .onAppear(perform: unifyWakeTimesOnce)
        .alert(String(localized: "Notifications are off"), isPresented: $showNotifDeniedAlert) {
            Button(String(localized: "Open Settings")) { Self.openNotificationSettings() }
            Button(String(localized: "Not now"), role: .cancel) {}
        } message: {
            Text("Turn on notifications for NOOP in Settings to get your wind-down reminder.")
        }
        .alert(String(localized: "Alarms are off for NOOP"), isPresented: $showAlarmDeniedAlert) {
            Button(String(localized: "Open Settings")) { Self.openNotificationSettings() }
            Button(String(localized: "Not now"), role: .cancel) {}
        } message: {
            Text("Allow NOOP to schedule alarms in Settings to have your iPhone ring at your wake time.")
        }
    }

    /// Whether the iPhone alarm is on AND can ring here.
    private var phoneRings: Bool { phoneAlarmStored && PhoneWakeAlarm.isSupported }

    /// Deep-link to the OS notification settings so a user who denied can flip it back on — the system
    /// permission dialog only appears once, so Settings is the only recovery path.
    private static func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    // A small Rest-tinted hero: the night's shape (wind-down → usual wake) and, when an alarm is on, how
    // long until it goes off. It's about winding down to sleep, so it reads in the Rest world (indigo).
    private var windowHero: some View {
        ZStack {
            ScenicHeroBackground(domain: .rest)
                .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 12) {
                Text("Tonight").strandOverline()
                // Both figures resolve the NEXT wake, per-day override included, so a Saturday lie-in
                // shows Saturday's pair rather than the base time or a blank.
                let wake = nextWakeMinutes
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    heroTime(label: "Wind down",
                             time: windDownOn ? timeLabel(WindDownNudge.nudgeMinuteOfDay(forWake: wake)) : "—",
                             tint: StrandPalette.restColor)
                    Image(systemName: "arrow.right")
                        .font(StrandFont.glyph(13, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .accessibilityHidden(true)
                    // Named "Usual wake", not "Wake": it is the schedule's time, and whether anything
                    // actually wakes you then depends on the alarms, which the countdown answers.
                    heroTime(label: "Usual wake",
                             time: timeLabel(wake),
                             tint: StrandPalette.restBright)
                    // The alarm is deliberately NOT a third figure on this arrow: the arrow is an
                    // arithmetic pair (the nudge is derived from the wake time). It gets the countdown.
                    Spacer(minLength: 0)
                }
                // How long until an alarm actually goes off, plus the date that settles "tonight or
                // tomorrow". Exactly one countdown on the screen. The TimelineView wraps ONLY this block,
                // so the 60s tick cannot re-render the rest of the screen.
                TimelineView(.periodic(from: .now, by: 60)) { tick in
                    if let countdown = strapAlarmCountdown(from: tick.date) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(countdown)
                                .font(StrandFont.number(22))
                                .foregroundStyle(StrandPalette.accent)
                                .fixedSize(horizontal: false, vertical: true)
                            if let stamp = nextStrapAlarmStamp(from: tick.date) {
                                Text(stamp)
                                    .font(StrandFont.footnote)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(20)
        }
        .accessibilityElement(children: .combine)
    }

    private func heroTime(label: LocalizedStringKey, time: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).strandOverline()
            Text(time)
                .font(StrandFont.number(28))
                .foregroundStyle(tint)
        }
    }

    // MARK: - Shared row pieces

    private func cardTitle(_ title: LocalizedStringKey, icon: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(icon: icon)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
        }
    }

    /// One switch with a one-line explanation under its title. The toggle reads its title to VoiceOver.
    private func toggleRow(_ title: LocalizedStringKey, detail: Text, icon: String, tint: Color,
                           isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(icon: icon)
                .font(StrandFont.glyph(17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                detail
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden().toggleStyle(.switch).tint(StrandPalette.accent)
                .accessibilityLabel(Text(title))
        }
        .frame(minHeight: 44)
    }

    // MARK: - Wake schedule

    /// The one wake schedule on this screen: a base time, the alarm days and optional per-day times.
    ///
    /// Every alarm and the wind-down reminder read this card, so there is one time to set and one answer
    /// to "what wakes me". It is shown whatever the switches say, because the reminder needs a wake time
    /// just as much as the alarms do.
    private var wakeScheduleCard: some View {
        StrandCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                cardTitle("Wake up", icon: "sunrise.fill", tint: StrandPalette.restBright)

                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Usual wake time")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                        // Says when this time wakes anybody, beside the picker people actually read.
                        Group {
                            if PhoneWakeAlarm.isSupported {
                                Text("Wakes you only when an alarm below is on.")
                            } else {
                                Text("Wakes you only when the strap alarm is on.")
                            }
                        }
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    DatePicker("", selection: wakeBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden().datePickerStyle(.compact)
                        .accessibilityLabel("Your usual wake time")
                }
                .frame(minHeight: 44)

                // The days the alarms go off, shared by the iPhone alarm and the strap buzz. The reminder
                // ignores it and fires every evening.
                if behavior.smartAlarmEnabled || phoneRings {
                    Divider().overlay(StrandPalette.hairline)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Alarm days")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                        alarmWeekdayPicker
                    }
                }

                Divider().overlay(StrandPalette.hairline)
                perDaySection
            }
            // The reminder keeps its own copy of the base time; mirror every change so the two never
            // drift apart again.
            .onChangeCompat(of: behavior.smartAlarmMinutes) { minutes in
                WindDownNudge.setWakeMinutes(minutes)
                rearmStrapAlarmIfOn()
            }
            // Deselecting a day leaves its per-day time alone: the reminder still fires that evening and
            // still reads it, and the time is back as it was if the day is selected again.
            .onChangeCompat(of: behavior.smartAlarmWeekdays) { _ in rearmStrapAlarmIfOn() }
        }
    }

    // PR#554: per-day wake times. Off (or nothing set) means every day uses the usual time above. All seven
    // days are listed whatever the alarm days: the reminder fires every evening, so any day can need one.
    @ViewBuilder private var perDaySection: some View {
        HStack(alignment: .center, spacing: 16) {
            Text("Different time per day")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            Spacer()
            Toggle("", isOn: $perDayOn)
                .labelsHidden().toggleStyle(.switch).tint(StrandPalette.accent)
                .accessibilityLabel("Different wake time per day")
                .onChangeCompat(of: perDayOn) { on in
                    // Turning the section OFF clears every override; turning it ON only reveals the editor.
                    if !on {
                        for weekday in 1...7 { WindDownNudge.setWakeOverride(weekday: weekday, minutes: nil) }
                        overrides = [:]
                        // #1864: re-arm so the alarms drop the per-day times and revert to the single one.
                        rearmStrapAlarmIfOn()
                    }
                }
        }
        .frame(minHeight: 44)

        if perDayOn {
            VStack(spacing: 6) {
                ForEach(Self.weekdayOrder, id: \.self) { weekday in
                    weekdayOverrideRow(weekday)
                }
            }
        }
    }

    // MARK: - Alarms

    /// What wakes you: the iPhone's loud AlarmKit alarm (iOS 26+) and the strap's silent firmware buzz,
    /// as two switches on the one schedule above.
    private var alarmsCard: some View {
        StrandCard(padding: 20, tint: (phoneRings || behavior.smartAlarmEnabled) ? StrandPalette.accent : nil) {
            VStack(alignment: .leading, spacing: 14) {
                cardTitle("Wake me with", icon: "alarm.fill", tint: StrandPalette.accent)

                if PhoneWakeAlarm.isSupported {
                    toggleRow("iPhone alarm",
                              detail: Text("Loud, even on silent."),
                              icon: "bell.badge.fill", tint: StrandPalette.accent,
                              isOn: phoneAlarmBinding)
                        .disabled(phoneAlarmBusy)
                    Divider().overlay(StrandPalette.hairline)
                }

                toggleRow("Strap buzz",
                          detail: Text("A silent vibration on your wrist."),
                          icon: "applewatch", tint: StrandPalette.accent,
                          isOn: $behavior.smartAlarmEnabled)

                if behavior.smartAlarmEnabled { strapStatus }

                // Without AlarmKit nothing on this phone can sound through silent mode, so say so once.
                if !PhoneWakeAlarm.isSupported {
                    Text("The strap can't make a sound. Keep a Clock alarm as your backup.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.statusWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onChangeCompat(of: behavior.smartAlarmEnabled) { _ in model.applySmartAlarm() }
        }
    }

    /// The strap alarm's state, only when it needs saying. #864: a WHOOP 5/MG arms its firmware alarm only
    /// with Protocol probes on (`BLEManager.armStrapAlarm` logs "not armed" otherwise), so the card must
    /// not imply a buzz that will never come. A 4.0 is confirmed (PR #535) and needs no caveat.
    @ViewBuilder private var strapStatus: some View {
        if model.whoop5Detected && !PuffinExperiment.isEnabled {
            Text("WHOOP 5/MG: turn on Protocol probes in Test Centre, or the strap won't buzz.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
        } else if model.whoop5Detected {
            Text("Experimental on WHOOP 5/MG. It may not buzz.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            // #1706: ask the strap what it actually has stored; the reply lands in the strap log and the
            // debug export. Shown unconditionally: `getStrapAlarm` no-ops and logs when nothing is
            // connected, and observing LiveState here would re-render the screen on every HR tick.
            Button {
                model.ble.getStrapAlarm()
            } label: {
                Text("Check what the strap has stored")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.accent)
            }
            .buttonStyle(.plain)
            .padding(.leading, 40)
        }
    }

    /// Flipping the switch schedules or cancels the system alarm first; the stored value follows what the
    /// system actually did, so a refused permission leaves the switch off and explains why.
    private var phoneAlarmBinding: Binding<Bool> {
        Binding(
            get: { phoneRings },
            set: { on in
                phoneAlarmBusy = true
                Task { @MainActor in
                    if on {
                        let outcome = await PhoneWakeAlarm.enable(minutes: behavior.smartAlarmMinutes,
                                                                  weekdays: behavior.smartAlarmWeekdays,
                                                                  overrides: overrides)
                        if outcome == .denied { showAlarmDeniedAlert = true }
                    } else {
                        await PhoneWakeAlarm.disable()
                    }
                    phoneAlarmBusy = false
                    // The strap's backup notification stands down while the iPhone alarm rings, and
                    // comes back when it is switched off.
                    rearmStrapAlarmIfOn()
                }
            }
        )
    }

    // #34: shown ONLY when the strap has repeatedly reported back a different alarm time than we sent —
    // i.e. its firmware is refusing the write. Gated on the alarm being on and a rejection STREAK (≥2) so a
    // one-off readback quirk never nags.
    @ViewBuilder private var strapRejectedCard: some View {
        if behavior.smartAlarmEnabled && alarmRejectStreak >= 2 {
            StrandCard(padding: 20) {
                HStack(alignment: .top, spacing: 12) {
                    Image(icon: "exclamationmark.triangle.fill")
                        .foregroundStyle(StrandPalette.statusWarning)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your strap isn't accepting the alarm")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("It keeps reporting a different time. Reset it in the WHOOP app, or charge and reconnect it.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: - Wind-down

    private var windDownCard: some View {
        // Rest-tinted when armed so the active state reads in the sleep world; neutral when off.
        StrandCard(padding: 20, tint: windDownOn ? StrandPalette.restColor : nil) {
            toggleRow("Wind-down reminder",
                      // The next reminder, from the same next wake the hero shows.
                      detail: windDownOn
                        ? Text("You'll be reminded around \(timeLabel(WindDownNudge.nudgeMinuteOfDay(forWake: nextWakeMinutes))).")
                        : Text("A calm nudge in the evening."),
                      icon: "moon.zzz.fill", tint: StrandPalette.restColor,
                      isOn: $windDownOn)
                .onChangeCompat(of: windDownOn) { on in
                    WindDownNudge.setEnabled(on) { outcome in
                        // Denied at the OS level: the reminder can never fire, so reflect reality
                        // (revert the switch) and surface the path to Settings.
                        if outcome == .denied {
                            windDownOn = false
                            showNotifDeniedAlert = true
                        }
                    }
                }
        }
    }

    /// Whether switching the alarm on actually arms anything that will go off.
    ///
    /// A WHOOP 5/MG arms its firmware alarm only with Experimental on: `BLEManager.armStrapAlarm` logs
    /// "not armed" and returns otherwise. That is the #864 case, reported by a 5/MG owner whose strap
    /// never buzzed while this card told them it was armed, and the card carries a warning for it.
    ///
    /// A countdown is a promise, so it must not be made for an alarm that will not exist. On macOS there
    /// is not even a fallback to fall back to: `scheduleSmartAlarmBackupNotification` is `#if os(iOS)`
    /// with no `#else`, so in that state nothing whatsoever happens at the chosen time. Saying "Alarm in
    /// 18 hours" directly above the line admitting the strap is NOT armed would reintroduce the exact
    /// honesty bug one row up from its own fix.
    ///
    /// A strap that is merely disconnected is NOT excluded here: `armStrapAlarm` queues and arms on
    /// reconnect, so the alarm is real and the countdown to it is true.
    private var strapAlarmWillArm: Bool {
        !(model.whoop5Detected && !PuffinExperiment.isEnabled)
    }

    /// The one moment every alarm readout on this screen is derived from, or nil when nothing will fire.
    ///
    /// Single funnel on purpose. This resolver was called from three places, each repeating the gate and
    /// the argument list, which is three chances for one of them to drift from what the strap is actually
    /// armed with. `nextSmartAlarmDate` is the same pure function `applySmartAlarm` arms from, and the
    /// overrides go in so a day with its own time resolves to THAT time.
    ///
    /// `from` is a parameter so the ticking countdown re-resolves against the clock it is given rather
    /// than a `Date()` captured somewhere else.
    private func nextStrapAlarm(from now: Date = Date()) -> Date? {
        // Either alarm counts: both ring at this one schedule, so the next fire is the same instant.
        guard (behavior.smartAlarmEnabled && strapAlarmWillArm) || phoneRings else { return nil }
        return AppModel.nextSmartAlarmDate(minutes: behavior.smartAlarmMinutes,
                                           weekdays: behavior.smartAlarmWeekdays,
                                           overrides: overrides,
                                           from: now)
    }

    /// The next alarm as a weekday, date and time: "Mon 21 Sep 10:28".
    ///
    /// The absolute companion to the countdown, the way a phone's clock app pairs them. "In 17 hours" is
    /// what you want at a glance; the stamp underneath is what you check when the answer matters, and it
    /// carries the DATE, which is what actually settles "tonight or tomorrow".
    ///
    /// Takes the SAME clock the countdown was resolved from. Reading `Date()` here instead would give the
    /// two lines two clocks up to a tick apart, and `nextSmartAlarmDate` returns the next strictly-future
    /// fire: straddle that moment and the countdown says "less than a minute" while the stamp names
    /// tomorrow. Two lines disagreeing about one fact is the exact defect this screen exists to remove.
    private func nextStrapAlarmStamp(from now: Date = Date()) -> String? {
        nextStrapAlarm(from: now).map { date in
            let formatter = DateFormatter()
            formatter.locale = AppLanguage.activeLocale
            formatter.setLocalizedDateFormatFromTemplate("EEE d MMM jj:mm")
            return formatter.string(from: date)
        }
    }

    /// How long until the strap alarm next buzzes, as "18 hours, 6 minutes", or nil when no alarm is set.
    ///
    /// A wall-clock time answers "when", but not "is that tonight or tomorrow", which is the question an
    /// alarm actually raises when you are looking at it in the evening. Resolved through the same
    /// `nextSmartAlarmDate` the strap is armed from, so a per-day override counts down to ITS time.
    ///
    /// `DateComponentsFormatter` rather than hand-built text because the unit words pluralise differently
    /// per language, and an app that ships nine of them should not be writing "1 hours".
    private func strapAlarmCountdown(from now: Date) -> String? {
        guard let next = nextStrapAlarm(from: now) else { return nil }
        let seconds = next.timeIntervalSince(now)
        // Under a minute there is no useful number left, and "in 0 minutes" reads like a bug.
        guard seconds >= 60 else { return String(localized: "Alarm in less than a minute") }
        let formatter = DateComponentsFormatter()
        formatter.calendar = {
            var cal = Calendar.current
            cal.locale = AppLanguage.activeLocale
            return cal
        }()
        formatter.unitsStyle = .full
        // Days included because a weekday-restricted alarm can be up to a week out, and "151 hours" is
        // not an answer. Leading zero units are dropped, so a same-day alarm stays "18 hours, 6 minutes".
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.zeroFormattingBehavior = .dropAll
        formatter.maximumUnitCount = 3
        guard let span = formatter.string(from: seconds), !span.isEmpty else { return nil }
        return String(localized: "Alarm in \(span)")
    }

    /// The wake minute of the next wake from now, per-day override included. Drives the hero pair and the
    /// reminder line, so both describe the same night.
    private var nextWakeMinutes: Int {
        let weekday = Self.nextWakeWeekday(base: behavior.smartAlarmMinutes, overrides: overrides, now: Date())
        return overrides[weekday] ?? behavior.smartAlarmMinutes
    }

    /// The Calendar weekday (1=Sun…7=Sat) of the next wake: today's while its wake time is still ahead,
    /// otherwise tomorrow's. Pure so the edge around the wake minute is unit-testable.
    nonisolated static func nextWakeWeekday(base: Int, overrides: [Int: Int], now: Date,
                                            calendar: Calendar = .current) -> Int {
        let today = calendar.component(.weekday, from: now)
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return minute < (overrides[today] ?? base) ? today : today % 7 + 1
    }

    /// Older builds stored the alarm's time and the reminder's wake time separately. This picks the one
    /// the user was actually relying on, for the one-time merge into a single schedule: the reminder's when
    /// only the reminder was on, otherwise the alarm's, because that is the time that wakes them.
    nonisolated static func unifiedWakeMinutes(alarmMinutes: Int, alarmEnabled: Bool,
                                               reminderMinutes: Int, reminderEnabled: Bool) -> Int {
        reminderEnabled && !alarmEnabled ? reminderMinutes : alarmMinutes
    }

    /// Runs the merge above once per install. Only the copy that loses changes, and with the alarm on the
    /// alarm's copy always wins, so this can never re-time a strap alarm that is armed.
    private func unifyWakeTimesOnce() {
        let doneKey = "alarm.wakeTimesUnified"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        let minutes = Self.unifiedWakeMinutes(alarmMinutes: behavior.smartAlarmMinutes,
                                              alarmEnabled: behavior.smartAlarmEnabled,
                                              reminderMinutes: WindDownNudge.wakeMinutes,
                                              reminderEnabled: WindDownNudge.isEnabled)
        if behavior.smartAlarmMinutes != minutes { behavior.smartAlarmMinutes = minutes }
        if WindDownNudge.wakeMinutes != minutes { WindDownNudge.setWakeMinutes(minutes) }
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    /// Re-arms the strap alarm after a schedule edit, only while it is on. The schedule is now editable
    /// with the alarm off (the reminder uses it too), and `applySmartAlarm` with the alarm off writes a
    /// disable to the strap, which an edit to the reminder's times has no reason to send.
    ///
    /// Also moves the iPhone alarm, which rings at the same schedule.
    private func rearmStrapAlarmIfOn() {
        if behavior.smartAlarmEnabled { model.applySmartAlarm() }
        let minutes = behavior.smartAlarmMinutes, weekdays = behavior.smartAlarmWeekdays, overrides = overrides
        Task { @MainActor in
            await PhoneWakeAlarm.sync(minutes: minutes, weekdays: weekdays, overrides: overrides)
        }
    }

    /// One weekday's override row: the day name, the effective wake time (override or default), a picker to
    /// set it, and a clear control shown only when an override exists for that day.
    private func weekdayOverrideRow(_ weekday: Int) -> some View {
        let effective = overrides[weekday] ?? behavior.smartAlarmMinutes
        let hasOverride = overrides[weekday] != nil
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.weekdayName(weekday))
                    .font(StrandFont.subhead)
                    .foregroundStyle(hasOverride ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                // Without this a row reading 13:00 looks like a decision someone made for that day,
                // when it is just the usual wake time showing through. The strap alarm may well fire
                // at a different hour on exactly these days.
                if !hasOverride {
                    Text("no time of its own")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
            .frame(width: 120, alignment: .leading)
            Spacer(minLength: 0)
            if hasOverride {
                Button {
                    WindDownNudge.setWakeOverride(weekday: weekday, minutes: nil)
                    overrides[weekday] = nil
                    // #1864: re-arm so clearing an override reverts that day's wake to the default time
                    // on the strap alarm + backup notification too, not just the wind-down nudge.
                    rearmStrapAlarmIfOn()
                } label: {
                    Image(icon: "arrow.uturn.backward")
                        .font(StrandFont.glyph(12, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(Self.weekdayName(weekday)) override, use the default wake time")
            }
            DatePicker("", selection: overrideBinding(weekday, effective: effective),
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityLabel("\(Self.weekdayName(weekday)) wake time")
        }
        // A day with its own time sits on an inset fill, so the exceptions stand out from the days that
        // just show the usual time through.
        .padding(.horizontal, NoopMetrics.space3)
        .padding(.vertical, NoopMetrics.space1)
        .background {
            if hasOverride {
                RoundedRectangle(cornerRadius: NoopMetrics.space3, style: .continuous)
                    .fill(StrandPalette.surfaceInset)
            }
        }
    }

    /// A binding for one weekday's wake override — reads the effective minute, writes a NEW override (a pick
    /// always sets that day's override) into both the store and the local mirror, rescheduling via the store.
    private func overrideBinding(_ weekday: Int, effective: Int) -> Binding<Date> {
        Binding(
            get: {
                var c = DateComponents()
                c.hour = effective / 60
                c.minute = effective % 60
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                let m = (c.hour ?? 7) * 60 + (c.minute ?? 0)
                WindDownNudge.setWakeOverride(weekday: weekday, minutes: m)
                overrides[weekday] = m
                // #1864: re-arm the strap alarm + backup notification so the new per-day time takes
                // effect immediately, not just the wind-down reminder. Without this the override moved
                // only the evening nudge and left the wake on the default time.
                rearmStrapAlarmIfOn()
            }
        )
    }

    /// Full weekday name for a Calendar weekday number (1=Sun…7=Sat).
    private static func weekdayName(_ dow: Int) -> String {
        let names = [String(localized: "Sunday"), String(localized: "Monday"), String(localized: "Tuesday"),
                     String(localized: "Wednesday"), String(localized: "Thursday"), String(localized: "Friday"),
                     String(localized: "Saturday")]
        return (1...7).contains(dow) ? names[dow - 1] : String(localized: "Day \(dow)")
    }

    private func timeLabel(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    // MARK: - Strap alarm weekday picker (#766, moved here from Automations, behaviour intact)

    private var alarmWeekdayPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Self.weekdayOrder, id: \.self) { dow in
                    let selected = Self.alarmWeekdayIsSelected(dow, in: behavior.smartAlarmWeekdays)
                    Text(Self.alarmWeekdayInitial(dow))
                        .font(StrandFont.caption)
                        .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(selected ? StrandPalette.accent : StrandPalette.surfaceInset, in: Circle())
                        .contentShape(Circle())
                        .onTapGesture { behavior.smartAlarmWeekdays = Self.alarmToggledWeekday(dow, in: behavior.smartAlarmWeekdays) }
                        .accessibilityLabel(Self.weekdayName(dow))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(Self.alarmWeekdaySummary(behavior.smartAlarmWeekdays))
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Bridges the shared wake time (stored as the strap alarm's minutes since midnight) to a DatePicker.
    private var wakeBinding: Binding<Date> {
        Binding(
            get: {
                var c = DateComponents()
                c.hour = behavior.smartAlarmMinutes / 60
                c.minute = behavior.smartAlarmMinutes % 60
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                behavior.smartAlarmMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
            }
        )
    }

    // The strap-alarm weekday rules: pure + nonisolated so they stay unit-testable. Kept byte-identical
    // to the originals in AutomationsView (only renamed with an `alarm` prefix to avoid colliding with
    // this view's full-name `weekdayName`).

    /// A day reads as "on" when the set is empty (= every day) or explicitly contains it.
    nonisolated static func alarmWeekdayIsSelected(_ dow: Int, in days: Set<Int>) -> Bool {
        days.isEmpty || days.contains(dow)
    }

    /// Toggle one weekday, normalising "every day" at both ends so the empty set always means every day.
    nonisolated static func alarmToggledWeekday(_ dow: Int, in days: Set<Int>) -> Set<Int> {
        var next: Set<Int>
        if days.isEmpty {
            next = Set(1...7)
            next.remove(dow)
        } else if days.contains(dow) {
            next = days
            next.remove(dow)
        } else {
            next = days
            next.insert(dow)
        }
        return next.count == 7 ? [] : next
    }

    /// Human-readable summary of the selection.
    nonisolated static func alarmWeekdaySummary(_ days: Set<Int>) -> String {
        if days.isEmpty || days.count == 7 { return String(localized: "Every day") }
        if days == Set(2...6) { return String(localized: "Weekdays") }
        if days == Set([1, 7]) { return String(localized: "Weekends") }
        return weekdayOrder.filter { days.contains($0) }.map { alarmWeekdayShort($0) }.joined(separator: ", ")
    }

    /// One-letter day chip. Derived from the localized short name so the initials follow the
    /// language (and Tue/Thu or Sat/Sun never share a single collision-prone key). English output
    /// is byte-identical to the old hardcoded initials.
    private static func alarmWeekdayInitial(_ dow: Int) -> String {
        let short = alarmWeekdayShort(dow)
        return short == "?" ? "?" : String(short.prefix(1))
    }

    nonisolated private static func alarmWeekdayShort(_ dow: Int) -> String {
        switch dow {
        case 1: return String(localized: "Sun")
        case 2: return String(localized: "Mon")
        case 3: return String(localized: "Tue")
        case 4: return String(localized: "Wed")
        case 5: return String(localized: "Thu")
        case 6: return String(localized: "Fri")
        case 7: return String(localized: "Sat")
        default: return "?"
        }
    }
}
