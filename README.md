> **Private source repo.** The public face of Zenith is https://github.com/Redfox-OSS/Zenith (downloads, install guide, media). See "Two repositories" in [AGENTS.md](AGENTS.md).

<p align="center"><img src="docs/images/icon.png" width="128" alt="Zenith's icon: a black notch spilling warm light"></p>

# Zenith

**A Dynamic Island for the Mac notch.** Free, open source, native, and built to cost nothing while it sits there.

Zenith turns the camera notch into a live surface. It shows what's playing, replaces the volume and brightness pop-ups,
reports your battery and headphones, and opens into a small panel when you rest the pointer on it. It's written in Swift
with AppKit and Core Animation. There's no Electron, no web view, and no telemetry.

> **Version 1.0.** Free and open source. Requires macOS 15 Sequoia or later; best on a MacBook with a notch.

<p align="center">
  <a href="docs/media/zenith.mp4"><img src="docs/images/video-poster.png" width="720" alt="Zenith's product video: a laptop opens, the camera moves in to the notch, and the island shows Now Playing, volume, AirPods, a timer, the file tray, the calendar and Claude Code"></a>
  <br>
  <sub><b><a href="docs/media/zenith.mp4">▶ Watch the 42-second video</a></b></sub>
</p>

## Install

**[⬇ Download the latest Zenith](https://github.com/Redfox-OSS/Zenith/releases/latest)** (the `Zenith-<version>.dmg` file, hosted on the public repo).

1. **Open the DMG and drag Zenith onto Applications.** Or double-click Zenith in the DMG and click **Move to Applications** when it asks.
<a id="opening-it-the-first-time"></a>

2. **Open Zenith.** The first time, macOS stops it with "Apple could not verify Zenith…". Click **Done** (not *Move to Trash*).
3. **Allow it once.** Open **System Settings › Privacy & Security**, scroll down to **Security** and click **Open Anyway** next to "Zenith was blocked to protect your Mac". Confirm with Touch ID or your password.

<p align="center">
  <img src="docs/images/open-anyway.png" width="560" alt="System Settings › Privacy & Security, Security section: “Zenith” was blocked to protect your Mac, with an Open Anyway button">
</p>

4. **Say hello.** A short welcome shows how to open the island and turns on Open at Login. Zenith now lives in the notch and the menu bar; there's no Dock icon.

Why the extra step? Zenith isn't notarized by Apple, which needs a paid developer account. You only allow it once per download.
Prefer Terminal? `xattr -dr com.apple.quarantine /Applications/Zenith.app` does the same.

Updating, uninstalling and troubleshooting are in **[INSTALL.md](INSTALL.md)**.

<p align="center">
  <img src="docs/images/now-playing.png" width="560" alt="Zenith's open panel playing a track: time, tray and battery beside the camera, album art, title, artist, scrubber, transport controls and a volume slider">
</p>
<p align="center">
  <img src="docs/images/compact.png" width="420" alt="Compact island: album art left of the camera, live bars to the right">
  &nbsp;
  <img src="docs/images/volume-hud.png" width="420" alt="Volume HUD: the island widens at notch height, Sound left of the camera and the level bar right of it">
</p>

## Features

**The island**
- **Matches your notch exactly.** It's built from the screen's real notch geometry, so at rest you can't tell it apart from the hardware.
- **Opens when you rest the pointer on the notch.** It opens about 30 ms after the pointer settles (adjustable) and ignores a pointer sweeping past on its way to the menu bar.
  - It can also open on click, or with **⌃⌥Space**. **Esc** closes it.
- **Moves like liquid.**
  - Core Animation springs run in the render server, so morphs don't depend on the app's main thread.
  - The island swells the instant the pointer arrives.
  - Content springs in from the notch.
  - Every motion can be interrupted halfway.
- **Pages:** with music playing you can still check the calendar or a timer. Swipe sideways in the open island to move between live activities and the calendar.
- **Trackpad gestures:** pull down to open, swipe up to close.
- **Several activities at once.** A priority arbiter picks what owns the island; up to two more show as side bubbles.
- **Three styles:** solid Black (the default, indistinguishable from the notch), Glass (clears quickly under a lit edge) and a progressive Blur.
- **Stays out of the way:**
  - It hides in full-screen apps, during Mission Control and while a game is in front, and never appears in screenshots or screen shares.
  - It works on Macs without a notch (as a floating pill) and on external displays.

**Live activities**
- **Now Playing** from any app: album art and animated bars beside the camera, plus a player with a scrubber and transport controls.
  - **Up next for Spotify:** the next songs in your queue, after a one-time sign-in with your own free Spotify app.
  - The accent colour comes from the album art.
  - The panel peeks when the track changes.
- **Volume, brightness and keyboard backlight.** Zenith takes the media keys, so macOS's own pop-up never shows, only Zenith's.
  - Hold ⌥⇧ for quarter steps.
  - Keys Zenith can't handle pass through to macOS. That covers ⌥ (which opens settings), HDMI outputs and a closed lid.
- **Battery:** plugged in, unplugged, fully charged, low battery, and Low Power Mode.
- **Calendar** (opt-in): a countdown before each event, a Join button for video calls, and today's events beside a month view when nothing is playing.
- **Camera and microphone in use.**
- **AirPods, earbuds and wired earphones** connecting, each with its own picture, and battery levels where the device reports them.
- **Timers and Pomodoro** from the menu bar or the island's right-click menu. Pomodoro has Classic, Deep Work and Sprint presets, or your own focus, break and round lengths.
- **Download progress** from Safari, Chrome and other browsers.
- **When nothing is live**, the closed island can show the battery, the time or the date.

**Your own live activities**
- A local **Activity API** (a Unix socket only your account can reach) and a `zenith` command:
  ```sh
  zenith show build "Building" --trailing 42% --progress 0.42 --symbol hammer
  zenith end build
  ```
  An activity can have a button on its open card, and every one has a × to remove it. `zenith watch` prints a line for each, so a script can act on them:
  ```sh
  zenith show focus "Focus" --trailing 24:10 --action Pause --ttl 600
  zenith watch   # {"event":"action","id":"focus","action":"Pause"}, {"event":"dismissed","id":"focus"}
  ```
- **Claude Code:** one click in Settings › Integrations installs hooks that show each session in the island: working (with time elapsed and what it's doing), **Needs you** when it asks for permission, and **Done** when it finishes. Click a session to jump to the app it runs in.
- **Builds:** Gradle builds (Android Studio and the command line) and Xcode builds show in the island while they run, counting up, then **Done** or **Failed**. Xcode needs no setup; Gradle is one click in Settings › Integrations.

**Phone sharing** (opt-in)
- **Send files to an Android phone from the notch.** Drag a file up and drop it on **Send to a phone**. Pick your phone if it shows its name, or scan the code with its camera. The code turns into your picture as it sends. No app on the phone, no account, no cloud: it goes straight over your Wi-Fi.
- **Receive from the phone too.** Share with Quick Share, choose your Mac, compare the PIN and click **Accept**. The file lands in Downloads and in the tray.
- Also from Finder's right-click menu (**Send with Zenith**) and **Share** menu, the tray's right-click menu and the menu bar. Folders go as a zip.

<p align="center">
  <img src="docs/images/phone-sharing.png" width="440" alt="Sending a file to a phone: the QR code's squares turn into the file's picture, with 55% and 4 seconds left beside it">
</p>

**File tray**
- Drag files toward the notch and the island opens a drop zone, even over full-screen apps and from the Dock. Drop them to keep them for later.
- Open the tray any time with the tray button beside the time in the open island.
- Drag them back out into any app, or open, reveal, copy or AirDrop them from the tray.
- Files are kept as bookmarks, never copied, so the tray takes no disk space and follows files you move.

Everything is event-driven: nothing polls, and a feature you've turned off doesn't run at all.

## Performance

Measured on a 14" MacBook Pro (M1 Pro, 120 Hz) with every feature on, using
[`Tools/perf/perf_gate.sh`](Tools/perf/perf_gate.sh), which fails the build when a budget is missed.

| | Budget | Zenith |
|---|---|---|
| CPU at rest (60 s, nothing showing or an activity in the ears) | 0.0% | **0.0%**, 0 wakeups |
| Memory | < 35 MB | **14 MB** at rest · 18 MB with an activity |
| CPU while music plays (animated bars) | < 1% | **0.0%** (the bars animate in the render server) |
| CPU while opening and closing non-stop | < 3% | **1.1%** |
| Dropped frames, morph retargeted every 200 ms | 0 | **0** |

Every measurement and decision is written up in [`docs/decisions`](docs/decisions).

## Build and run

Requirements:
- macOS 15 Sequoia or later;
- Xcode 26 or later;
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/Redfox-OSS/Zenith-source.git
```

```bash
cd Zenith-source && xcodegen generate
```

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
```

```bash
open build/dd/Build/Products/Release/Zenith.app
```

Run the tests with:

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -derivedDataPath build/dd test
```

Zenith lives in the menu bar (the capsule icon). Settings are under that menu, or the gear in the open panel.

### Permissions

Zenith asks only when you turn a feature on, and never asks for Screen Recording.

| Feature | Permission |
|---|---|
| Island, Now Playing, battery, camera/mic indicator | none |
| Replacing the volume and brightness pop-ups | **Accessibility** (System Settings › Privacy & Security › Accessibility) |
| AirPods and headphones | Bluetooth |
| Phone sharing (opt-in) | Local Network |
| Music/Spotify controls, Spotify shuffle/repeat | Automation |
| Calendar events (opt-in) | Calendars |
| File tray, after a relaunch, for files kept from Desktop, Documents or Downloads | Files and Folders (asked once per folder) |

Builds from source are ad-hoc signed. macOS ties the Accessibility permission to the exact binary, so after rebuilding,
untick and re-tick Zenith in that list. (Release downloads don't have this problem.)

## How it works

The code is split into Swift packages under `Packages/`, generated into an Xcode project by `project.yml`.

| Module | What's in it |
|---|---|
| `IslandCore` | Pure Swift: notch geometry, the island path builder, state machine, activity arbiter, spring maths, motion tokens. Fully unit-tested. |
| `IslandRender` | The windows and the morph: a fixed transparent stage plus two small sensor windows, so no window is resized while the island moves. Hover intent, gestures, multi-display. |
| `IslandUI` | SwiftUI content for the panel and peeks, design tokens, Settings. |
| `Providers` | Event sources: media keys, CoreAudio, DisplayServices, IOKit power, CoreMediaIO, IOBluetooth, Now Playing. |
| `Platform` | Private frameworks opened with `dlopen`, checked symbol by symbol, each behind a kill switch (`defaults write dev.debz.zenith Zenith.disable.<feature> -bool YES`). |

**Now Playing:** since macOS 15.4, MediaRemote only answers Apple-signed processes. Zenith ships a small helper
library ([`Helpers/NowPlaying`](Helpers/NowPlaying)) that Apple's `/usr/bin/perl` loads. The helper streams changes as JSON
lines and takes commands back, and it exits when Zenith does. See [ADR 0002](docs/decisions/0002-now-playing-signing.md).

## Roadmap

| Milestone | Scope | |
|---|---|---|
| M0 · Spike | Notch geometry, morph engine chosen with Instruments data | ✅ |
| M1 · Surface | State machine, hover/click/keyboard/trackpad, multi-display, Settings | ✅ |
| M2 · Pulse | Now Playing, system HUDs, battery, devices, camera/mic | ✅ |
| M3 · Shelf | File tray with drag-to-notch, quick actions · clipboard history next | ◐ |
| M4 · Today | Calendar, timers, Keep Awake, downloads | ✅ |
| M5 · Open | Activity API: CLI, socket, Claude Code hooks · URL scheme, MCP server, Codex next | ◐ |
| M6 · 1.0 | Onboarding, move-to-Applications, laid-out disk image · next: Lock Screen widgets, automatic updates, Homebrew | ✅ |

Release DMGs are built by [`Tools/release/make_dmg.sh`](Tools/release/make_dmg.sh). It lays out the disk image window, and signs with a stable certificate so permissions survive updates. Given a Developer ID, it also notarizes and staples the app and the disk image.

The full plan is in [`PLAN.md`](PLAN.md).

## Contributing

Issues and pull requests are welcome. Before opening a PR:
- `xcodebuild … build` has **0 warnings** (Swift 6, strict concurrency);
- the tests pass;
- for anything that animates or runs in the background, `Tools/perf/perf_gate.sh` passes.

Never copy GPL code into Zenith; ideas only.

## Licence

[MIT](LICENSE) © 2026 Debayan G and Zenith contributors.
