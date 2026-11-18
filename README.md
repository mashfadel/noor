<p align="center">
  <img src="docs/assets/noor/icon.png" alt="Noor" width="96">
</p>

<h1 align="center">Noor</h1>

<p align="center"><b>Your WHOOP strap, read on your own iPhone. Offline, on-device, no account, no cloud.</b></p>

<p align="center">
  <img alt="iOS 26+" src="https://img.shields.io/badge/iOS-26%2B-2EF2D0?style=flat-square">
  <img alt="Works with WHOOP 4.0 and 5.0" src="https://img.shields.io/badge/works%20with-WHOOP%204.0%20%C2%B7%205.0-FF5FC8?style=flat-square">
  <img alt="Local first" src="https://img.shields.io/badge/data-on%20device-3B82F6?style=flat-square">
  <a href="LICENSE"><img alt="License: PolyForm Noncommercial 1.0.0" src="https://img.shields.io/badge/license-PolyForm%20Noncommercial-6B737B?style=flat-square"></a>
</p>

<p align="center">
  <img src="docs/assets/noor/today.png" alt="Today: Sleep, Recovery and Strain dials, Noor Age, My Day" width="200">
  &nbsp;
  <img src="docs/assets/noor/sleep.png" alt="Sleep score with alarms and sleep marks" width="200">
  &nbsp;
  <img src="docs/assets/noor/trends.png" alt="Trends: this week's Recovery, Strain and Sleep" width="200">
  &nbsp;
  <img src="docs/assets/noor/healthspan.png" alt="Healthspan: Noor Age and pace of aging" width="200">
</p>
<p align="center"><sub>Today · Sleep · Trends · Healthspan. Screenshots are from the simulator running the built-in synthetic demo data, not a real person's health data.</sub></p>

---

## What Noor is

Noor is an iPhone app for **WHOOP 4.0 and 5.0/MG straps** that works without the WHOOP app, a WHOOP
account or a subscription. It pairs with the strap over Bluetooth, keeps everything in a SQLite
database on the phone, and computes **Sleep, Recovery and Strain** (plus HRV, resting heart rate,
SpO₂, skin temperature and respiration) locally.

Noor is a personal fork of [**NOOP**](https://github.com/ryanbr/noop), the open, offline WHOOP
companion. NOOP does the protocol, storage and analytics work; Noor is an iOS-first redesign on top of
it:

- **Today:** glowing Sleep / Recovery / Strain dials, a **Noor Age** card, and **My Day** (today's
  activities plus tonight's sleep plan and smart alarm).
- **Healthspan:** a single page with your Noor Age, your pace of aging (needs about 10 weeks of
  history), and the Sleep / Activity / Fitness factors behind it.
- **Live heart rate** whenever the app is open, a Live Activity and Dynamic Island, and Home Screen /
  Lock Screen widgets in the Noor style.
- **Apple Health** write-back of sleep, workouts and heart data after each sync (steps come from
  Apple Health itself, so there is one step count everywhere).
- **Automatic daily backup** to iCloud Drive › Noor.
- **The strap buzzes on incoming calls** (toggle in Settings).
- WHOOP-style naming and scales: Recovery and Sleep in %, Strain on the 0–21 scale.

Everything NOOP can do is still underneath: history offload, workout detection, Trends, Insights,
breathing and interval tools, imports from a WHOOP CSV export or Apple Health. The full upstream
feature and protocol write-up is kept at [`docs/NOOP_README.md`](docs/NOOP_README.md).

> **Not affiliated with WHOOP.** Noor is an independent, unofficial interoperability project, not
> affiliated with or endorsed by WHOOP, Inc. Use it only with a strap you own. **Noor is not a
> medical device**; every score is an approximation. See [`DISCLAIMER.md`](DISCLAIMER.md).

### Strap support

| Strap | Status |
|---|---|
| **WHOOP 4.0** | ✅ The tested path: live HR, history offload, Sleep, Recovery, Strain. |
| **WHOOP 5.0 / MG** | 🧪 Live heart rate works. Deeper metrics are still being decoded. Read the pairing note in [`docs/NOOP_README.md`](docs/NOOP_README.md#pairing-a-whoop-50--mg--read-this-first) first. |

A strap holds a Bluetooth bond with **one device at a time**. Quit the official WHOOP app (or turn
that phone's Bluetooth off) before pairing with Noor.

---

## Run it

There are no downloads; you build Noor from source with Xcode. Pick one of the two paths below.

### Requirements

- A Mac with **Xcode 26 or newer** (the app uses iOS 26 Liquid Glass APIs).
- **XcodeGen** to generate the Xcode project: `brew install xcodegen`.
- For a real phone: an iPhone on **iOS 26+** and an Apple ID signed in to Xcode.

### 1. Try it in the simulator (no strap, no Apple account)

This builds a Debug copy and fills it with 120 days of **synthetic** demo data, so every screen has
something to show.

```bash
git clone https://github.com/mashfadel/noor.git
```

```bash
cd noor && xcodegen generate
```

```bash
xcodebuild -project Strand.xcodeproj -scheme Noor -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO build
```

```bash
open -a Simulator && xcrun simctl boot "iPhone 17 Pro" 2>/dev/null; \
  xcrun simctl install booted build/dd/Build/Products/Debug-iphonesimulator/Noor.app && \
  xcrun simctl launch booted co.zaat.noor --demo-seed
```

The first launch takes about 20 seconds while the demo data is generated. `--demo-seed` skips
onboarding, only seeds an empty database, and is compiled out of Release builds. Use any simulator
you have installed (`xcrun simctl list devices available`); the bundle id differs if you set your own
prefix (see below).

Prefer Xcode? Run `xcodegen generate`, `open Strand.xcodeproj`, pick the **Noor** scheme and a
simulator, and add `--demo-seed` under *Edit Scheme › Run › Arguments* before pressing ⌘R.

### 2. Put it on your iPhone (with your strap)

1. **Give the build your own identifiers.** Bundle ids and the App Group must be unique to your
   Apple account:

   ```bash
   cp Config/BundleIdSecrets.example.xcconfig Config/BundleIdSecrets.xcconfig
   ```

   Edit `Config/BundleIdSecrets.xcconfig` and set `BUNDLE_ID_PREFIX` to your own reverse-domain
   prefix (for example `com.yourname`) and `DEVELOPMENT_TEAM` to your Team ID. The file is
   gitignored. Then run `xcodegen generate` again.

2. **Open and sign.** `open Strand.xcodeproj`, select the **Noor** scheme and your iPhone. If Xcode
   asks, choose your Team under *Signing & Capabilities* for the **Noor** and **NOOPiOSWidgets**
   targets.

3. **Build a Release copy.** Debug builds score roughly 10× slower on a phone. In Xcode use
   *Product › Scheme › Edit Scheme › Run › Build Configuration › Release*, or from the terminal:

   ```bash
   xcodebuild -project Strand.xcodeproj -scheme Noor -configuration Release \
     -destination 'platform=iOS,name=<your iPhone name>' \
     -derivedDataPath build/dd-device -allowProvisioningUpdates build
   ```

   ```bash
   xcrun devicectl device install app --device <your iPhone name> \
     build/dd-device/Build/Products/Release-iphoneos/Noor.app
   ```

4. **First launch.** Turn on *Developer Mode* if iOS asks (Settings › Privacy & Security), and trust
   your developer profile under Settings › General › VPN & Device Management. Then walk through
   onboarding, allow Bluetooth and Apple Health, and pair the strap from the strap button on Today.
   Live heart rate appears straight away; Sleep and Strain after the first sync; Recovery after a few
   nights of baseline. Importing a WHOOP data export (More › Data Sources) fills your history at once.

> **Signing notes.** Noor asks for **HealthKit**, an **App Group** (for widgets) and an **iCloud**
> container (for the daily backup). Apple's free *Personal Team* does not offer iCloud containers, so
> a free account will fail signing on that capability. Either use a paid Apple Developer account, or
> delete the three `com.apple.developer.icloud…` / `ubiquity…` entitlement lines for the `Noor` target
> in `project.yml`, re-run `xcodegen generate`, and live without the iCloud backup. Apps signed with a
> free account also stop launching after 7 days until you rebuild.

macOS and Android: the upstream NOOP macOS app (scheme **Strand**) and Android app (`android/`) are
still in this repository and build as described in [`docs/BUILD.md`](docs/BUILD.md), but the Noor
redesign is iOS only.

---

## Working on Noor with an AI coding agent

The repository is set up for Claude Code, Codex and similar agents: [`AGENTS.md`](AGENTS.md) (also
loaded through [`CLAUDE.md`](CLAUDE.md)) is the map of the codebase, its rules and its build/test
commands. To get an agent going, open a session in an empty folder and paste:

```text
Clone https://github.com/mashfadel/noor and read its AGENTS.md and README.md.
Then build the "Noor" iOS scheme for the simulator and launch it with demo data
(README › "Try it in the simulator"), take a screenshot of the Today screen, and
tell me the app is running. After that, wait for my instructions.
Rules: work on a branch, never commit Strand.xcodeproj (it is generated from
project.yml), and if a change touches analytics also run `swift test` in
Packages/StrandAnalytics.
```

Useful facts for agents and humans alike:

| What | Where / how |
|---|---|
| iOS app (Noor) | scheme **Noor**, target sources in `StrandiOS/`, `StrandiOSShared/`, widgets in `StrandiOSWidgets/` |
| Shared screens & data layer | `Strand/` (shared with the macOS app; keep both compiling) |
| Protocol, storage, scoring | Swift packages in `Packages/` (`WhoopProtocol`, `WhoopStore`, `StrandAnalytics`, …) |
| Xcode project | generated: edit `project.yml`, then `xcodegen generate` |
| Fast tests | `cd Packages/StrandAnalytics && swift test` (no Xcode project, no strap) |
| App tests | `xcodebuild -project Strand.xcodeproj -scheme Strand -destination 'platform=macOS' test` |
| Demo data | launch a Debug build with `--demo-seed`; `--demo-screen <name>` opens one screen |
| Versioning | bump `CURRENT_PROJECT_VERSION` in `project.yml` for every build you install |
| Design rules | only `StrandPalette` / `StrandFont` tokens and shared components, no hard-coded colours |

Bluetooth behaviour cannot be tested in the simulator; anything touching the strap connection has to
be checked on a real phone and strap.

---

## Privacy

There is no Noor server, account or telemetry. Strap data, imports and scores stay in the app's
SQLite database on your phone. Data leaves only through things you turn on: Apple Health write-back,
the iCloud Drive backup in your own iCloud, exports you make, and the optional AI Coach if you add
your own API key. Details: [`docs/PRIVACY_SECURITY.md`](docs/PRIVACY_SECURITY.md).

## Credits and license

Noor is built on [**NOOP**](https://github.com/ryanbr/noop) and the community protocol work it
credits (`johnmiddleton12/my-whoop` for WHOOP 4.0, `b-nnett/goose` for WHOOP 5.0/MG), with
[GRDB.swift](https://github.com/groue/GRDB.swift) and
[ZIPFoundation](https://github.com/weichsel/ZIPFoundation). Full credits in
[`ATTRIBUTION.md`](ATTRIBUTION.md). The Inter typeface is used under the SIL Open Font License.

Source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE): free for personal and
other non-commercial use, not for sale or paid products. Keep the `LICENSE` and copyright notice
intact when you share or fork it.
