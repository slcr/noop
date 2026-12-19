import SwiftUI

/// The app's icon set: Tabler outlines, addressed by the SF Symbol name they replace.
///
/// A name without an entry renders the SF Symbol, which is intended for small controls (chevrons,
/// checkmarks, close) and for sports. After editing the map, run `Tools/generate_tabler_symbols.py`.
public enum TablerIcons {
    static let map: [String: String] = [
        // Navigation and destinations
        "house": "home", "house.fill": "home",
        "chart.xyaxis.line": "chart-line", "chart.line.uptrend.xyaxis": "trending-up",
        "moon.stars": "moon-stars", "moon.stars.fill": "moon-stars",
        "square.grid.2x2": "layout-grid", "square.grid.2x2.fill": "layout-grid",
        "safari": "compass",
        "wand.and.sparkles": "wand", "wand.and.stars": "robot",
        "brain.head.profile": "brain", "sparkles": "sparkles",
        "lightbulb.fill": "bulb", "rectangle.split.2x1.fill": "arrows-diff",
        "figure.run": "run", "dumbbell": "barbell", "dumbbell.fill": "barbell",
        "heart.text.square": "heartbeat", "heart.text.square.fill": "heartbeat",
        "books.vertical": "books", "books.vertical.fill": "books", "book.closed": "book",
        "bolt.heart": "heart-bolt", "bolt.heart.fill": "heart-bolt",
        "wind": "wind", "timer": "stopwatch",
        "waveform.path": "wave-sine", "waveform.path.ecg": "activity",
        "waveform.path.ecg.rectangle": "device-heart-monitor",
        "square.stack.3d.up": "stack-2", "square.stack.3d.up.fill": "stack-2",
        "figure.walk": "walk", "figure.walk.motion": "walk",
        "externaldrive.fill": "database", "externaldrive.fill.badge.icloud": "cloud-upload",
        "icloud.and.arrow.up": "cloud-upload",
        "list.bullet.rectangle": "list-details", "checklist.checked": "list-check",
        "stethoscope": "stethoscope", "mic.fill": "microphone",
        "gearshape": "settings", "gearshape.fill": "settings",
        "badge.plus.radiowaves.right": "device-watch-plus",

        // Body and metrics
        "heart.fill": "heart", "heart.circle": "heart", "heart.circle.fill": "heart",
        "lungs.fill": "lungs", "flame": "flame", "flame.fill": "flame",
        "bolt": "bolt", "bolt.fill": "bolt", "bolt.slash": "bolt-off",
        "drop": "droplet", "drop.fill": "droplet", "drop.circle": "droplet",
        "drop.degreesign": "temperature", "thermometer.medium": "temperature",
        "scalemass.fill": "scale", "moon.fill": "moon", "moon.haze": "moon",
        "moon.zzz": "zzz", "moon.zzz.fill": "zzz", "powersleep": "zzz",
        "bed.double": "bed", "bed.double.fill": "bed",
        "sun.max": "sun", "sun.max.fill": "sun", "sunrise.fill": "sunrise",
        "gauge.medium": "gauge", "gauge.with.dots.needle.50percent": "gauge",
        "gauge.with.dots.needle.67percent": "gauge", "gauge.with.dots.needle.bottom.50percent": "gauge",
        "water.waves": "ripple", "waterbottle.fill": "bottle", "cup.and.saucer.fill": "coffee",
        "fork.knife": "tools-kitchen-2", "face.smiling": "mood-smile",
        "function": "math-function",
        "chart.bar": "chart-bar", "chart.bar.fill": "chart-bar", "chart.bar.xaxis": "chart-bar",
        "chart.bar.doc.horizontal": "report-analytics",

        // Time, alerts and status
        "alarm.fill": "alarm", "calendar": "calendar", "calendar.badge.exclamationmark": "calendar-exclamation",
        "clock": "clock", "clock.fill": "clock", "clock.arrow.circlepath": "history",
        "clock.badge.checkmark": "clock-check", "hourglass": "hourglass",
        "bell": "bell", "bell.badge": "bell-ringing", "bell.badge.fill": "bell-ringing", "bell.slash": "bell-off",
        "info.circle": "info-circle", "info.circle.fill": "info-circle",
        "questionmark.circle": "help-circle",
        "exclamationmark.triangle": "alert-triangle", "exclamationmark.triangle.fill": "alert-triangle",
        "exclamationmark.circle": "alert-circle", "exclamationmark.circle.fill": "alert-circle",
        "battery.0": "battery", "battery.25": "battery-1", "battery.50": "battery-2",
        "battery.75": "battery-3", "battery.75percent": "battery-3", "battery.100": "battery-4",
        "battery.100.bolt": "battery-charging",
        "flag.fill": "flag", "flag.2.crossed.fill": "flag-3", "star.fill": "star",
        "shield.lefthalf.filled": "shield-half", "lock.shield": "shield-lock",
        "lock.fill": "lock", "lock.open.fill": "lock-open", "key.fill": "key", "key.horizontal": "key",

        // Devices and data
        "applewatch": "device-watch", "applewatch.side.right": "device-watch",
        "applewatch.radiowaves.left.and.right": "device-watch",
        "iphone": "device-mobile", "iphone.gen3": "device-mobile",
        "antenna.radiowaves.left.and.right": "antenna-bars-5",
        "antenna.radiowaves.left.and.right.slash": "antenna-bars-off",
        "dot.radiowaves.left.and.right": "broadcast", "sensor.tag.radiowaves.forward": "broadcast",
        "tray.and.arrow.down": "download", "tray.and.arrow.down.fill": "download", "tray.full": "inbox",
        "square.and.arrow.down": "download", "square.and.arrow.down.fill": "download",
        "square.and.arrow.up": "share-2", "square.and.arrow.up.fill": "share-2",
        "square.and.arrow.up.on.square.fill": "share-2",
        "doc.on.doc": "copy", "doc.on.clipboard": "clipboard", "doc.richtext": "file-text",
        "doc.badge.plus": "file-plus", "doc.text.magnifyingglass": "file-search",
        "folder": "folder", "link": "link", "flask": "flask", "flask.fill": "flask", "testtube.2": "test-pipe",
        "ladybug": "bug",

        // Actions
        "pencil": "pencil", "pencil.circle": "pencil", "pencil.circle.fill": "pencil",
        "square.and.pencil": "edit", "trash": "trash", "trash.slash": "trash-off",
        "slider.horizontal.3": "adjustments-horizontal", "magnifyingglass": "search",
        "play.fill": "player-play", "pause.fill": "player-pause", "stop.fill": "player-stop",
        "arrow.clockwise": "refresh", "arrow.triangle.2.circlepath": "refresh",
        "arrow.uturn.backward": "arrow-back-up",
        "mappin.and.ellipse": "map-pin", "location.fill": "map-pin",
        "message.fill": "message", "envelope.fill": "mail",
        "paperplane": "send", "paperplane.fill": "send", "person.fill": "user",
        "hand.raised.fill": "hand-stop", "hand.tap.fill": "hand-finger",
        "speaker.wave.2.fill": "volume", "speaker.slash.fill": "volume-off",
    ]
}

public extension Image {
    /// The Tabler icon for an SF Symbol name, or that SF Symbol when none is mapped.
    init(icon name: String) {
        if let tabler = TablerIcons.map[name] {
            // Without a label VoiceOver would read the asset name.
            self.init("tabler." + tabler, bundle: .module,
                      label: Text(verbatim: tabler.replacingOccurrences(of: "-", with: " ")))
        } else {
            self.init(systemName: name)
        }
    }
}

public extension Label where Title == Text, Icon == Image {
    init(_ title: LocalizedStringKey, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }
}
