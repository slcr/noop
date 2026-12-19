# Contributing to NOOP

Thanks for your interest in contributing. NOOP is a standalone, fully **offline**
companion app for WHOOP 4.0 and 5.0 / MG straps — it pairs over Bluetooth, stores
everything on-device in SQLite, and computes recovery / strain / HRV / sleep
locally. No servers, no accounts, no data leaving the device.

This file is a quick orientation. The **full contributing guide** —
repository layout, the design-system rules, the BLE safety contract, how to add a
metric / screen / command / migration, and the commit conventions — lives in
[`docs/CONTRIBUTING.md`](docs/CONTRIBUTING.md). Read that before opening a
non-trivial PR.

> NOOP is not affiliated with, endorsed by, or connected to WHOOP, Inc., and is
> not a medical device. See [`DISCLAIMER.md`](DISCLAIMER.md).

---

## Quick start

The codebase is reusable Swift packages (`Packages/`) plus thin macOS,
iOS and watchOS apps. The fastest feedback loop is the
packages — they build and test on their own, no Xcode project and no strap needed.

### Swift packages

```bash
# Test just the package you touched (substitute the name):
cd Packages/WhoopProtocol && swift build && swift test
```

The five packages are `WhoopProtocol` (BLE framing / decode), `WhoopStore`
(SQLite persistence), `StrandAnalytics` (recovery / strain / HRV / sleep math),
`StrandImport` (WHOOP CSV + Apple Health importers), and `StrandDesign` (the
SwiftUI design system).

### macOS app

The Xcode project is generated from `project.yml` and is **not** committed.

```bash
brew install xcodegen
xcodegen generate         # regenerate after any project.yml or file add/remove
open Strand.xcodeproj     # build and run from Xcode
```

For a runnable, ad-hoc-signed `NOOP.app` without an Apple ID, see
[`docs/BUILD.md`](docs/BUILD.md).

---

## What CI checks

Some GitHub Actions workflows run on *every* PR; others are path-filtered and only run when
you touch what they cover. All of them compile and run unit tests only — no code signing, no
secrets, no release. The table is the source of truth, deliberately — the section this
replaced led with a count, and a count in prose is what goes stale while the list below it
looks fine.

The check names GitHub shows you are **job** names, which do not resemble the workflow
names. That column is why this table exists:

| Check you see | Workflow | Runs when |
|---|---|---|
| `check` | **i18n Coverage** (`i18n-coverage.yml`) | every PR |
| `doc-comments` | **Source Hygiene** (`source-hygiene.yml`) | every PR |
| `linux-capture` | **Tools Python CI** (`tools-python.yml`) | every PR |
| `windows-capture` | **Tools Python CI (Windows)** (`tools-python-windows.yml`) | `Tools/linux-capture/**` |
| `test (…)`, `tools (…)` | **Swift Packages CI** (`swift-packages.yml`) | `Packages/**`, the `Tools/SleepBench`, `Tools/SleepPSG` and `Tools/Backfill` packages, `Strand/Liquid/LiquidCore.swift` |
| `build (Strand, …)`, `build (NOOPiOS, …)` | **App build** (`app-build.yml`) | `Strand/**`, `StrandTests/**`, `StrandiOS/**`, `StrandiOSShared/**`, `StrandiOSWidgets/**`, `NOOPWatch/**`, `NOOPWatchComplications/**`, `Packages/**`, `project.yml`, its own workflow file |

**App build** compiles both Apple app targets and runs `StrandTests` on its macOS leg;
the iOS leg is compile-only. It is active on relevant PRs. Package checks alone do not
validate app-target Swift: build locally or verify the Apple app checks passed on the
current PR head.
App build has no push trigger, so a direct non-release commit to `main` needs a manual
dispatch. See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md#what-ci-gates--and-what-it-deliberately-doesnt)
for the validation limits and checks gated at release time.

If CI fails on your PR, fix the cause rather than working around it. Never commit
generated output (`Strand.xcodeproj/`) or any secrets, keystores, or `local.properties`.

---

## Submitting a PR

1. One concern per PR where practical (keep protocol, schema and UI changes
   separate).
2. Fill in the [PR template](.github/PULL_REQUEST_TEMPLATE.md).
3. For anything on the BLE path, state what you tested **on real hardware** and on
   which strap. A green build is not proof a command behaves correctly.
4. For analytics changes, add a test and cite the method. If the change alters a
   scoring output, follow [`docs/VALIDATION_PROTOCOL.md`](docs/VALIDATION_PROTOCOL.md)
   and paste its checklist into the PR — a scoring change with no held-out number
   may ship behind a flag, but may not be described as an improvement.
5. For UI changes, use `StrandDesign` tokens only — no hardcoded colors, fonts,
   or spacing.

By opening a pull request you agree your contribution is licensed under the same
terms as the project — see [`LICENSE`](LICENSE).

---

## Reporting issues

- **Bugs and feature requests:** open an issue using the templates in
  [`.github/ISSUE_TEMPLATE`](.github/ISSUE_TEMPLATE). NOOP is on-device, so please
  leave out anything that identifies you.
- **Security issues:** see [`SECURITY.md`](SECURITY.md).

## Code of conduct

This project follows a [Code of Conduct](CODE_OF_CONDUCT.md). Be respectful and
keep discussion focused on the technical work.
