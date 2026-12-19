# AGENTS.md — working on NOOP (personal Apple-only fork)

This is a personal, standalone, Apple-only fork (`slcr/noop`) of NOOP for **WHOOP 4.0 and 5.0 straps**, targeting **macOS, iOS, and watchOS**. Android, cross-platform parity tooling, and upstream contributor workflows have been removed.

Reference docs for depth:
- [`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md) — BLE safety contract, design-system rules, add-a-metric/screen/command recipes
- [`docs/BUILD.md`](docs/BUILD.md) — signing, XcodeGen, and local pairing
- [`docs/IOS.md`](docs/IOS.md) — iOS target, widgets, and Watch companion
- [`docs/SCOPE.md`](docs/SCOPE.md) — local-first boundaries (including optional self-hosted push and Home Assistant export)

## What NOOP is (and hard constraints)

NOOP is an **offline-by-default, on-device** companion app for WHOOP 4.0 and 5.0 straps. It pairs over Bluetooth, stores everything in on-device SQLite, and computes recovery, strain, HRV, and sleep locally.

Hard constraints:
- **No cloud dependency or telemetry** — keep strap sync, storage, and analytics strictly on-device. Optional one-way exports (Home Assistant state export, user-configured self-hosted HTTP push, AI Coach providers) stay explicit and opt-in, outside the strap sync path.
- **Clean-room interoperability only** — never add WHOOP firmware, decompiled app code, logos/assets, or DRM circumvention.
- **License:** [PolyForm Noncommercial 1.0.0](LICENSE) (personal / noncommercial use).

## Architecture at a glance

Core logic lives in **Swift packages**; each Apple platform is a thin app layer over them.

| Layer | Path | What lives here |
|---|---|---|
| Protocol (pure) | `Packages/WhoopProtocol` (and legacy `Packages/OuraProtocol`) | BLE frame parse, CRC, command/event/packet decode. **No CoreBluetooth.** |
| Storage | `Packages/WhoopStore` | GRDB/SQLite persistence: migrations, streams, caches. |
| Analytics (pure) | `Packages/StrandAnalytics` | HRV / recovery / strain / sleep / correlation math. Database-free. |
| Import | `Packages/StrandImport` | WHOOP CSV + Apple Health importers. |
| Design system | `Packages/StrandDesign` | SwiftUI tokens (`StrandPalette`, `StrandFont`, `NoopVisualStyle`), components, charts. |
| Local access | `Packages/NoopLocalAccess` | Local data export / access helpers. |
| macOS + shared app | `Strand/` (scheme **Strand**, product `NOOP`, macOS 13+) | `BLE/` (CoreBluetooth), `Collect/`, `Data/` (Repository), `Liquid/`, `Screens/`, `App/` (`RootView`/`ContentView` = macOS sidebar shell). Shared with iOS where a file isn't macOS-only. |
| iOS & watchOS app | `StrandiOS/` (scheme **NOOPiOS**, iOS 17+), `StrandiOSShared/`, `StrandiOSWidgets/`, `NOOPWatch/`, `NOOPWatchComplications/` | `StrandiOSApp` (@main), `RootTabView` (iOS tab shell), Live Activities, widgets, watch app. |

`project.yml` is the **XcodeGen source of truth**; `Strand.xcodeproj/` is generated — never hand-edit or commit it. Re-run `xcodegen generate` after adding/removing files or editing `project.yml`.

**Where new code goes:** the more wire-level (bytes) or math-level a change is, the deeper into `Packages/` it belongs — and the more it should be covered by `swift test` with no app, no strap, and no CoreBluetooth. Never add `import AppKit` / `import UIKit` / `import CoreBluetooth` under `Packages/`; guard platform code with `#if canImport(AppKit)` / `#elseif canImport(UIKit)`.

## Build & test loops

Local signing overrides live in the gitignored `Config/BundleIdSecrets.xcconfig` (copied from `Config/BundleIdSecrets.example.xcconfig`) so `xcodegen generate` preserves your bundle prefix, App Group, Watch pairing, and Team ID.

```bash
# 1. Regenerate Xcode project after adding/removing files or editing project.yml
xcodegen generate

# 2. Swift packages (fastest; no Xcode, no strap)
for pkg in WhoopProtocol WhoopStore StrandAnalytics StrandImport StrandDesign NoopLocalAccess; do
  (cd "Packages/$pkg" && swift test)
done

# 3. macOS app + StrandTests (compile-check without signing, or omit CODE_SIGNING_ALLOWED=NO to build a signed app)
xcodebuild -project Strand.xcodeproj -scheme Strand \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test

# 4. iOS & watchOS builds
xcodebuild -project Strand.xcodeproj -scheme NOOPiOS \
  -destination 'generic/platform=iOS' CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build

xcodebuild -project Strand.xcodeproj -scheme NOOPWatch \
  -destination 'generic/platform=watchOS' CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

### iPhone releases (always)

Whenever a finished change is committed, or the user asks for an `.ipa`, publish it as a GitHub release on `slcr/noop`:

```bash
Tools/release-ios.sh               # build, tag v<version>-b<commit count>, upload the .ipa
Tools/release-ios.sh --no-publish  # only build/release/NOOP-…-ios.ipa, also works with uncommitted changes
```

The `.ipa` is for Sideloadly / AltStore / SideStore. The script pushes only the tag, not the branch. `Tools/release.sh` is the old upstream publisher: do not use it.

Important build notes:
- **Run `xcodebuild` sequentially** against `Strand.xcodeproj` — concurrent runs race on the shared SPM package cache (`grdb.swift`).
- **Package tests do not compile app targets.** When changing app-target Swift under `Strand/`, `StrandiOS*/`, or `NOOPWatch*/`, build both `Strand` (macOS) and `NOOPiOS` (iOS) — shared files (`TodayView`, `LiquidTodayView`, `Repository`, etc.) must compile for both.
- **Keep generated artifacts out of git:** `Strand.xcodeproj/`, `build/`, `.build/`, `*.app`, `DerivedData`, `Config/BundleIdSecrets.xcconfig`.
- **`.gitignore` ignores `Fixtures/`** globally — place new app-target test fixtures under `StrandTests/Resources/`.
- **BLE behavior cannot be unit-tested.** Anything on the CoreBluetooth / offload / live-HR path (`Strand/BLE`, `Strand/Collect`) must be validated on a real strap.

## Engineering & safety rules

- **BLE safety contract ([`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md)):** never add **destructive** commands — firmware/DFU, ship-mode, power-cycle, force-trim, fuel-gauge reset, or anything that can brick, wipe, or permanently alter the strap. Reversibility is the test; any new non-trivial write command must be confirmation-gated and never sent automatically. CRC-gate every inbound frame; no hardcoded hex frame bytes in app code (protocol facts live in `WhoopProtocol`).
- **`didBond` is load-bearing well beyond the handshake:** the bond watchdog, never-bonded auto-reconnect pause, and bond-refusal give-up all read it. Before making a path legitimately leave a strap unbonded, check every reader so those recovery mechanisms don't bounce the link.
- **Diagnostics must only assert what they can attribute:** never claim a cause from an unchecked status or completion; prefer silence or name the gap. Keep rare-event state transitions always-on, and gate chatty per-connect dumps behind Test Centre.
- **Single source of truth for displayed facts:** do not show the same metric/schedule from two independent computations that can disagree. Derive repeated readouts from one gated funnel and one clock, and gate promises (like alarm countdowns) on whether the action will actually fire.
- **Device / strap model resolution:** map registry `model` labels through the canonical resolver `DeviceFamily.forRegistryModel` — never scattered string compares (`"4.0"` vs `"WHOOP 4.0"`). Thread the registry's active strap ID rather than a raw BLE address.
- **Design system tokens:** keep UI colors, typography, spacing, and shared surfaces centralized in `Packages/StrandDesign` (`StrandPalette`, `StrandFont`, `NoopVisualStyle`, `StrandCard`, etc.) rather than scattering hardcoded values across screens.
- **Migrations:** always add a new versioned GRDB migration + test; never mutate an existing migration. Avoid destructive backfills or window-wide deletes.
- **Physiological signal validation:** WHOOP optical/motion buffers are fixed-N-samples-per-record, so naive spectral/autocorrelation methods can produce false peaks at the record period. Validate any new derived metric across varying inputs (multiple synthetic values / nights where the true value moves) before making it default or feeding downstream recovery/strain logic.
- **`doc_comment_lint` baseline behavior:** `Tools/doc_comment_lint.py` uses a per-file count baseline, not line numbers. If it flags pre-existing sites after your edit, inspect what *you* inserted (usually a declaration placed between a neighbour's doc comment and its target).
- **Platform shells:** macOS uses `ContentView`/`RootView` (sidebar, excluded from iOS); iOS uses `RootTabView` (tab shell). Deployment targets: macOS 13.0, iOS 17.0 (see `project.yml`).
