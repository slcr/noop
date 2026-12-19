#if os(iOS)
import SwiftUI
import AppIntents
import StrandDesign

/// Surfaces NOOP's already-registered App Intents (see StrandiOS/System/NOOPAppIntents.swift) in the
/// UI so users discover them. `NOOPShortcuts` auto-registers "Sync Strap", "Buzz Strap" and "Mark a Moment" with
/// Siri/Spotlight/Shortcuts, but nothing in-app advertised them — this is the iOS analogue of the
/// Mac's strap-double-tap-runs-a-Shortcut feature. Apple's `SiriTipView`/`ShortcutsLink` (iOS 16+)
/// do exactly that: tip the user on the spoken phrase and deep-link into the Shortcuts app, scoped to
/// this app automatically.
struct SiriShortcutsSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme

    private var tipStyle: SiriTipViewStyle {
        colorScheme == .dark ? .dark : .light
    }

    var body: some View {
        ScreenScaffold(title: "Siri & Shortcuts",
                       subtitle: "Run NOOP actions hands-free.",
                       topBackground: liquidScaffoldSky()) {
            tips
            shortcutsCard
        }
    }

    private var tips: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(icon: "mic.fill")
                        .font(StrandFont.glyph(16, weight: .semibold))
                        .foregroundStyle(NoopVisualStyle.iconPink)
                        .frame(width: 32, height: 32)
                        .background(NoopVisualStyle.iconPink.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    Text("Ready-made actions")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                Text("Sync your strap, buzz it or mark a moment from Siri, Spotlight, the Shortcuts app, or a Back-Tap / automation. No setup needed.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                SiriTipView(intent: SyncStrapIntent(), isVisible: .constant(true))
                    .siriTipViewStyle(tipStyle)
                SiriTipView(intent: BuzzStrapIntent(), isVisible: .constant(true))
                    .siriTipViewStyle(tipStyle)
                SiriTipView(intent: MarkMomentIntent(), isVisible: .constant(true))
                    .siriTipViewStyle(tipStyle)
            }
        }
    }

    private var shortcutsCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(icon: "square.stack.3d.up.fill")
                        .font(StrandFont.glyph(16, weight: .semibold))
                        .foregroundStyle(NoopVisualStyle.iconBlue)
                        .frame(width: 32, height: 32)
                        .background(NoopVisualStyle.iconBlue.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    Text("Build your own")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                Text("Wire NOOP's actions into a Back-Tap, a focus automation, or a longer Shortcut. For example, double-tap the back of your iPhone to buzz the strap.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                ShortcutsLink()
            }
        }
    }
}
#endif
