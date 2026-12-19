<p align="center">
  <img src="docs/assets/logo-v3.png" alt="NOOP logo" width="72">
</p>

<h1 align="center">NOOP</h1>

<p align="center"><b>Your WHOOP strap, read by your own iPhone, Mac and Apple Watch.</b><br>
No account, no subscription, no cloud.</p>

<p align="center">
  <img alt="Platforms: iOS 17+, macOS 13+, watchOS 10+" src="https://img.shields.io/badge/iOS%2017%2B%20%C2%B7%20macOS%2013%2B%20%C2%B7%20watchOS%2010%2B-4F5BD5?style=flat-square">
  <img alt="Works with WHOOP 4.0 and 5.0/MG" src="https://img.shields.io/badge/WHOOP-4.0%20%C2%B7%205.0%2FMG-6B737B?style=flat-square">
  <a href="LICENSE"><img alt="License: PolyForm Noncommercial 1.0.0" src="https://img.shields.io/badge/license-PolyForm%20Noncommercial-6B737B?style=flat-square"></a>
</p>

<p align="center">
  <img src="docs/assets/screenshots/today.webp" alt="Today screen with Effort, Charge and Rest rings, key metrics and workouts" width="30%">
  <img src="docs/assets/screenshots/sleep.webp" alt="Sleep screen with a 91% score over a moonlit lake" width="30%">
  <img src="docs/assets/screenshots/charge.webp" alt="Charge detail with its score and a one-month trend" width="30%">
</p>

NOOP connects to a WHOOP strap over Bluetooth, stores what it reads in a SQLite database on your
device, and works out recovery, strain, HRV and sleep there.

> **This is a personal, modified fork for Apple platforms.** It is based on
> [`ryanbr/noop`](https://github.com/ryanbr/noop), with a redesigned interface and the Android app
> removed. For Android or community support, go to that project. For iPhone, this fork publishes an
> `.ipa` for Sideloadly or AltStore under [Releases](https://github.com/slcr/noop/releases); see
> [how to install it](docs/IOS.md#install-sideload). Build the Mac and Watch apps from source.

> **Not affiliated with WHOOP, and not a medical device.** NOOP is an unofficial interoperability
> project, not endorsed by or connected to WHOOP, Inc. Use it only with a strap you own. Every score
> is an approximation, not clinical data. See the [disclaimer](DISCLAIMER.md).

**Contents:** [Screenshots](#screenshots) · [Features](#features) · [Strap support](#strap-support) ·
[Build it](#build-it) · [Pairing](#pairing) · [Privacy](#privacy) · [Architecture](#architecture) ·
[Credits](#credits-and-attribution) · [License](#license)

## Screenshots

All screenshots use the app's built-in synthetic demo data. None of it is a real person's health data.

### Three scores a day

**Effort** is how hard your heart worked, **Charge** is how recovered you are, and **Rest** is how well
you slept. Each runs from 0 to 100 and opens into its own history.

<p align="center">
  <img src="docs/assets/screenshots/effort.webp" alt="Effort detail over an alpine sunrise" width="24%">
  <img src="docs/assets/screenshots/charge.webp" alt="Charge detail over a still lake" width="24%">
  <img src="docs/assets/screenshots/rest.webp" alt="Rest detail over violet mountains" width="24%">
  <img src="docs/assets/screenshots/charge-breakdown.webp" alt="Breakdown of the points each signal added to or took from Charge" width="24%">
</p>

### Sleep and trends

<p align="center">
  <img src="docs/assets/screenshots/sleep.webp" alt="Sleep score, sleep marks and last night's times" width="24%">
  <img src="docs/assets/screenshots/sleep-stages.webp" alt="Time spent awake and in REM, light and deep sleep" width="24%">
  <img src="docs/assets/screenshots/trends.webp" alt="Three-month averages and Charge trend" width="24%">
  <img src="docs/assets/screenshots/compare.webp" alt="Charge and Rest overlaid on one chart" width="24%">
</p>

### Training and body

<p align="center">
  <img src="docs/assets/screenshots/workouts.webp" alt="Workouts with typical Effort for the week" width="24%">
  <img src="docs/assets/screenshots/intervals.webp" alt="Interval timer showing round 1 of 8" width="24%">
  <img src="docs/assets/screenshots/stress.webp" alt="Stress monitor with markers and history" width="24%">
  <img src="docs/assets/screenshots/breathe.webp" alt="Paced breathing at 5.5 breaths a minute" width="24%">
</p>

### Coach and insights

<p align="center">
  <img src="docs/assets/screenshots/coach-personality.webp" alt="Coach personality picker showing Friend" width="24%">
  <img src="docs/assets/screenshots/coach.webp" alt="Coach setup with provider, model and API key" width="24%">
  <img src="docs/assets/screenshots/insights.webp" alt="Daily journal for tracking habits" width="24%">
  <img src="docs/assets/screenshots/explore.webp" alt="Explore list of heart metrics" width="24%">
</p>

### Dark mode

<p align="center">
  <img src="docs/assets/screenshots/today-dark.webp" alt="Today in dark mode" width="24%">
  <img src="docs/assets/screenshots/trends-dark.webp" alt="Trends in dark mode" width="24%">
  <img src="docs/assets/screenshots/workouts-dark.webp" alt="Workouts in dark mode" width="24%">
  <img src="docs/assets/screenshots/stress-dark.webp" alt="Stress in dark mode" width="24%">
</p>

<details>
<summary><b>More screens</b></summary>

<p align="center">
  <img src="docs/assets/screenshots/today-classic.webp" alt="Optional classic Today over a mountain lake in the morning" width="24%">
  <img src="docs/assets/screenshots/sleep-dark.webp" alt="Sleep in dark mode" width="24%">
  <img src="docs/assets/screenshots/more.webp" alt="More tab with search and shortcuts" width="24%">
  <img src="docs/assets/screenshots/settings.webp" alt="Settings grouped by strap, app and scores" width="24%">
</p>

</details>

## Features

- **Sleep:** stages, efficiency, sleep debt, past nights, editable times and a strap alarm.
- **Heart and vitals:** live heart rate, HRV, resting heart rate, respiratory rate and skin temperature,
  where your strap supports them.
- **Training:** manual and detected workouts, heart-rate zones, a lift log, and an interval timer that
  buzzes the strap.
- **Stress and breathing:** a daily stress estimate and paced breathing with strap vibration.
- **Insights:** a journal, metric comparisons, and a ranking of the habits that move your Charge.
- **Coach:** optional AI chat using your own key for OpenAI, Anthropic, Google Gemini or OpenRouter, or
  any OpenAI-compatible server, including one you run locally.
- **Around the system:** iPhone widgets, Live Activities, Siri shortcuts, an Apple Watch app with
  complications, and a Mac menu-bar readout.
- **Your history:** imports from WHOOP CSV, Apple Health, Mi Fitness and nutrition apps, plus database
  backup.
- **Home Assistant:** optional export from iPhone to your own server. See the
  [setup guide](docs/HOME_ASSISTANT.md).

The [feature reference](docs/FEATURES.md) covers every screen, though parts of it still describe
upstream's Android app.

## Strap support

| From the strap | WHOOP 4.0 | WHOOP 5.0 / MG |
|---|:---:|:---:|
| Live heart rate and HRV | ✅ | ✅ |
| Sleep stages, recovery and strain | ✅ | ✅ |
| Stress and workout detection | ✅ | ✅ |
| Skin temperature | 🟡 | ✅ |
| Steps | 🟡 | ✅ |
| Respiratory rate | 🟡 | 🟡 |
| ECG | — | 🟡 |
| Blood oxygen (SpO₂) | — | — |
| Blood pressure | — | — |

✅ supported · 🟡 an estimate, experimental, or dependent on firmware · — not available from the strap

This matches the in-app **NOOP Limitations** screen. Sleep stages and all scores are estimates. SpO₂ can
still appear if you import it from WHOOP or Apple Health.

### Oura ring support

There is experimental support for reading an Oura ring you own. It has significant limits: for example,
it can't provide HRV, so a day with only ring data gets no Charge score. **Pairing can require a factory
reset of the ring.** Read the [Oura notes](docs/OURA_PROTOCOL.md) first.

## Build it

You need a Mac with a current version of Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/slcr/noop.git
cd noop
brew install xcodegen

# Use your own bundle ID prefix: edit BUNDLE_ID_PREFIX in the copied file
cp Config/BundleIdSecrets.example.xcconfig Config/BundleIdSecrets.xcconfig

xcodegen generate
open Strand.xcodeproj
```

Choose a scheme, select your signing team, and run:

| Scheme | Builds |
|---|---|
| `NOOPiOS` | iPhone app, widgets and Live Activities |
| `NOOPWatch` | Apple Watch app |
| `Strand` | Mac app, named NOOP |

With a free Apple ID, apps installed on an iPhone expire after seven days. The
[build guide](docs/BUILD.md) and [iOS guide](docs/IOS.md) cover signing in detail.

**No strap?** Add `--demo-seed` to the scheme's launch arguments in a Debug build. An empty database is
then filled with the synthetic data used in these screenshots.

## Pairing

A strap bonds with one device at a time, and yours is probably bonded to the WHOOP app.

1. Quit the WHOOP app, or turn off Bluetooth on the phone running it.
2. On a 5.0 or MG, tap the strap firmly and repeatedly until its LEDs flash blue.
3. In NOOP, open **More → Devices**, add your strap and follow the steps.

If heart rate works but history, alarms and vibration don't, the strap is connected without being bonded.
Disconnect it from everything else and pair again. You may need to pair again in the WHOOP app later.

Live heart rate appears straight away. Stored history follows over the next few minutes, and Charge needs
a few nights to learn your baseline. Importing your WHOOP history fills it in sooner.

## Privacy

NOOP has no server, account system, analytics or telemetry. Strap sync, storage and scoring all happen on
your device. These features do use the network:

| Feature | Default | What is sent |
|---|---|---|
| Update check | **On**, at most daily | A request to GitHub for the latest release of this fork. No health data |
| AI Coach | Off until you set up a provider | Your messages, plus health summaries if you allow them |
| Home Assistant export | Off | Daily metrics, recent heart rate and strap battery, to your server |
| Oura history import | Not in default builds | Sign-in and history requests to Oura |

Apple's workout route map can also load map data. Turn the update check off in **Settings → About**. The
[privacy and security document](docs/PRIVACY_SECURITY.md) has the full inventory and threat model.

## Architecture

```text
WHOOP strap ── Bluetooth ──▶ WhoopProtocol ──┐
                                             ├──▶ WhoopStore ──▶ StrandAnalytics ──▶ Apps
WHOOP CSV, Apple Health ───▶ StrandImport ───┘      (SQLite)        (scores)
```

| Path | Contents |
|---|---|
| `Packages/WhoopProtocol` | Bluetooth frame parsing and decoding |
| `Packages/WhoopStore` | SQLite storage and migrations |
| `Packages/StrandAnalytics` | HRV, recovery, strain and sleep calculations |
| `Packages/StrandImport` | File importers |
| `Packages/StrandDesign` | Colors, type, components and charts |
| `Strand/` | Mac app and code shared with iOS |
| `StrandiOS/`, `StrandiOSWidgets/` | iPhone app, widgets and Live Activities |
| `NOOPWatch/`, `NOOPWatchComplications/` | Apple Watch app and complications |

Run a package's tests with `swift test` from its folder; no strap is needed. To go deeper, see
[how the scores work](docs/ANALYTICS.md), the [architecture](docs/ARCHITECTURE.md), the
[Bluetooth protocol](docs/PROTOCOL.md) and the [contributing guide](docs/CONTRIBUTING.md).

## Credits and attribution

Most of NOOP was written by other people. This fork builds on:

- **[`ryanbr/noop`](https://github.com/ryanbr/noop)** and its
  [contributors](https://github.com/ryanbr/noop/graphs/contributors), the direct upstream, and
  **NoopApp**, who created NOOP and holds the copyright named in the license.
- **[`johnmiddleton12/my-whoop`](https://github.com/johnmiddleton12/my-whoop)**, the source of the
  WHOOP 4.0 protocol work and the original `WhoopProtocol` and `WhoopStore` packages.
- **[`b-nnett/goose`](https://github.com/b-nnett/goose)**, the source of the WHOOP 5.0/MG protocol work.

It also uses [GRDB.swift](https://github.com/groue/GRDB.swift),
[ZIPFoundation](https://github.com/weichsel/ZIPFoundation),
[MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui) and
[Tabler Icons](https://github.com/tabler/tabler-icons). The landscapes behind the
[Effort, Charge and Rest scores](docs/score-scene-prompts.md) and the
[classic Today](docs/day-scene-prompts.md) were generated with OpenAI's image tool.

[ATTRIBUTION.md](ATTRIBUTION.md) has the full credits, including Oura and Mi Band research.
[NOTICE](NOTICE) has the third-party license terms.

## License

NOOP's original work is available under the [PolyForm Noncommercial License 1.0.0](LICENSE): you can use,
change and share it for noncommercial purposes. It is source-available, not open source.

> Required Notice: Copyright 2026 NoopApp

Third-party code keeps its own terms. `my-whoop` and `goose` don't state a license, so the license above
doesn't grant rights to material that came from them. [NOTICE](NOTICE) explains which parts are affected.

"WHOOP", "Oura", "Apple Health" and other product names belong to their owners and are used here only to
identify compatible products.
