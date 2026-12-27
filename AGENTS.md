# AGENTS.md

Guidance for AI coding agents (and humans) working on Zenith. Read this first; it saves you from rediscovering how the app is put together.

## What Zenith is

A native macOS app that turns the MacBook camera notch into a "Dynamic Island". At rest it is invisible, drawn exactly inside the notch. Live activities show as small "ears" either side of the camera. A peek widens the island at notch height for alerts and volume/brightness HUDs. Resting the pointer on the notch opens a panel.

- **Language and frameworks:** Swift 6 with strict concurrency, AppKit for windows, events and the island shape, Core Animation for the morph, SwiftUI for panel content and Settings only.
- **Minimum OS:** macOS 15 Sequoia. Liquid Glass is used behind `#available(macOS 26, *)`.
- **Bundle id:** `dev.debz.zenith`. It's an agent app (`LSUIElement`): no Dock icon, a menu-bar status item, and no sandbox (it uses private APIs and global event monitors).
- **Source is private.** Repository: https://github.com/Redfox-OSS/Zenith-source (private). The public face is a separate, code-free repo: https://github.com/Redfox-OSS/Zenith. See "Two repositories" below.
- **Licence:** the source is no longer published. Releases up to 1.1.3 were published under MIT while the repo was public (2026-11-28 to 2026-12-04), and `LICENSE` here still says MIT; that grant applies to what was already published. The public repo carries no licence file.

## Two repositories

On 2026-12-04 the repo was split. **Do not mix them up, and never push source to the public one.**

| | Private source | Public side repo |
|---|---|---|
| URL | `Redfox-OSS/Zenith-source` | `Redfox-OSS/Zenith` |
| Contains | everything: code, PLAN, AGENTS, ADRs, perf tooling, Marketing | README, INSTALL.md, `docs/images`, `docs/media/zenith.mp4`, `docs/releases/*.md`. **No code.** |
| This checkout's `origin` | yes | no (clone it separately, e.g. into `~/debz/Zenith-public`) |
| Releases | none (old ones were moved) | **all DMG releases live here**, with `.sha256` |

Why: the public repo keeps the original name, so the in-app Settings link (`SettingsPages.swift`), the User-Agent in `LyricsProvider.swift`, and every old install link keep working. Anything that points at `github.com/Redfox-OSS/Zenith` points at the public repo by design.

What is mirrored (copy by hand, the public copies drift if you don't):
- `docs/releases/<version>.md`: copy, then remove source-only wording ("open source", links to `setup.md`, `PLAN.md`, `docs/decisions`, `Tools/`).
- `docs/images/*` and `docs/media/zenith.mp4`: copy as-is when they change.
- `INSTALL.md`: public copy is this file with "free and open source" changed to "free".
- `README.md`: the public README is a hand-edited derivative of this one. It keeps the intro, video, install, features, performance table and permissions. It drops Build and run, How it works, Roadmap, Contributing, and the MIT licence line, and ends with Feedback and a "source not published" licence note. When features change, edit both.

Commits to the public repo carry **no `Co-Authored-By` trailer**: GitHub lists co-authors as contributors, and the public repo lists only the maintainer (the two commits that had one were rewritten on 2026-12-07). `publish_public.sh` refuses to publish if one slips in.

Never put in the public repo: anything under `Packages/`, `App/`, `Helpers/`, `Tools/`, `Tests/`, `project.yml`, `PLAN.md`, `AGENTS.md`, `design.md`, `setup.md`, `docs/decisions`, `perf/`, signing files.

Note: the old public history (code included) still exists in forks and clones (one fork: `Naitik-ag/Zenith`). Making the repo private did not remove those.

## Non-negotiables

1. **Performance is a release gate.** At rest Zenith must cost nothing. Run `Tools/perf/perf_gate.sh` (about 5 minutes, and it quits the running Zenith) after anything that touches rendering, providers or timers. Budgets:

   | Metric | Budget |
   |---|---|
   | CPU at rest, over 60 s (dormant and compact) | ≤ 0.05 s |
   | Idle wakeups | < 1/s |
   | Memory footprint | < 35 MB |
   | App CPU while morphing | < 3 % |
   | Dropped frames when retargeting every 200 ms | 0 |

   The 700 ms hitch count has read 6 to 7 since 1.1.4 on the maintainer's Mac; compare with the previous release before blaming a change. A CPU miss at rest usually means the Mac was in use, or that a Claude Code session was updating its own activity in the notch (ten updates cost 0.09 s, more than a minute's budget). `Tools/perf/quiet_cpu.sh` measures the running Zenith and counts only untouched stretches; let the session go quiet too.
2. **Events, not polling.** Use CoreAudio listeners, IOKit sources, EventKit, NSWorkspace and distributed notifications, and `Progress` subscriptions. No `Timer`, `TimelineView` or display link while idle. A countdown wakes once per second only while it is visible. A turned-off feature doesn't run at all.
3. **No new warnings** under Swift 6 strict concurrency. A few old ones remain (`WelcomeWindow`, `XcodeBuildWatcher`, `SpotifyQueue`, `CalendarGridTests`); don't add to them.
4. **Pure rules go in `IslandCore` and get tests.** Geometry, state machine, arbiter, timers and calendar logic are pure Swift with no AppKit, and are unit-tested.
5. **Never block the menu bar.** At rest the hit areas cover exactly what is drawn. Zenith hides in full-screen apps, Mission Control and games, and never appears in screenshots or screen sharing (`sharingType = .none`).
6. **Permissions are progressive.** Ask only when the person turns a feature on. Never ask for Screen Recording.
7. **Accessibility.** Every control has a VoiceOver label, Reduce Motion swaps springs for fades, figures that change are tabular, and text meets 4.5:1 contrast.
8. **Repo text never names other apps.** Describe Zenith's design on its own terms. The exception is credit that is due: `QuickShareCore` names the public-domain project its protocol notes came from.

## Layout

```
project.yml              XcodeGen spec (the .xcodeproj is generated and git-ignored)
App/                     @main app: status item, menus, Settings window, install and welcome flow
  ZenithApp.swift        AppDelegate: wiring, status menu, Settings window, DEBUG preview flags
  PulseController.swift  Owns every provider; maps preferences to providers; timer/Pomodoro menus
  Installer.swift        Move-to-Applications (staged copy, quarantine cleared, DMG ejected, relaunch)
  WelcomeWindow.swift    First-run window: move step, welcome step, window flies into the notch
  ClaudeHooks.swift      Installs/removes Claude Code hooks in ~/.claude/settings.json (with backup)
  GradleHooks.swift      Installs/removes the Gradle init script (~/.gradle/init.d/zenith-builds.gradle)
  Zenith.entitlements    apple-events + calendars (hardened runtime)
Packages/
  IslandCore/            Pure Swift. NotchGeometry, IslandShape (IslandLayout, IslandPathBuilder),
                         IslandStateMachine, Activity + ActivityArbiter, MotionTokens, SpringSolver,
                         TimerModel (TimerRules, PomodoroPlan), CalendarModel, WeatherModel, DeviceArt,
                         IslandMaterial, IdleActivity, PeekQueue, ShelfModel, KeepAwakeRules,
                         ShareModel (ShareState, ShareGrid, ShareArt), QRCode
  IslandRender/          AppKit + Core Animation. IslandController (windows, morphs, pages, drags),
                         IslandCoordinator (the ActivitySink; arbiter, peeks, suppression),
                         IslandSurfaceView (CAShapeLayer island, materials), CompactLayers (ears,
                         bubbles), ContentHost (SwiftUI host + mask), DragWatcher, SystemObservers
                         (Mission Control, games), Panels (NSPanel subclasses), HotKeys
  IslandUI/              SwiftUI. IslandContentView (panel), PulseViews (HUD/alert ears), CalendarHome,
                         TrayView, ShareCard (PixelGrid), SettingsPages/SettingsView, Preferences (ZenithPreferences), Tokens
  Providers/             Event sources that feed the ActivitySink:
                         NowPlaying/ (helper stream, artwork, waveform, Music/Spotify scripting)
                         HUD/ (media-key tap, volume, brightness, keyboard backlight, outputs)
                         System/ (battery, Bluetooth, wired audio, privacy indicator, Focus, Keep Awake,
                         timers, downloads, idle activity), Calendar/, Weather/,
                         Share/ (ShareProvider: files to and from Android phones),
                         Builds/ (BuildProvider: running builds counting up; XcodeBuildWatcher)
  Platform/              Private API shims (dlopen + symbol checks): SkyLight space, private symbols
  QuickShareCore/        Google's Quick Share over Wi-Fi: sender, receiver, discovery, and `fakephone` for tests.
                         No Zenith types in it (ADR 0019)
  ActivityAPI/           Unix-socket server, message and event types, Claude Code session mapping
ShareExtension/          "Zenith" in the Share menu; hands files to the app over a named pasteboard
Helpers/NowPlaying/      libZenithNowPlaying.dylib + nowplaying.pl (loaded by /usr/bin/perl)
Tools/
  cli/zenith             The `zenith` CLI (bundled in the app's Resources)
  cli/claude-code-hook.sh
  gradle/                zenith-builds.gradle (init.d loader, Gradle ≥ 8.1) + zenith-flow.gradle (reports
                         build start/end to the socket; configuration-cache safe)
  perf/                  perf_gate.sh, measure.sh, hitch analysis scripts
  perf/quiet_cpu.sh      CPU of the running Zenith, counting only stretches when nobody touched the Mac
  perf/share_idle.sh     A minute at rest with phone sharing on
  perf/share_memory.sh   Memory through one send and three 40 MB receives
  release/               make_dmg.sh, dmg_background.swift, dmg_settings.py (dmgbuild)
  icon/make_icon.swift   Draws the app icon (style "glow" ships)
  dev/build.sh           Quick build printing only errors and warnings ("build exit: 0" = success)
  dev/share_e2e.sh       The real app against a pretend phone, both ways (replaces the running Zenith)
  dev/share_pick_test.sh A phone picked by name that turns up late: accepted, then declined
  dev/share_menu_test.sh The same through the Share menu entry
  dev/service_test.sh    The same through "Send with Zenith" in Finder
  dev/share_shots.sh     Pictures of every phone sharing state, without screen recording permission
  dev/drop_probe.sh      Which window would take a drop over the open tray
  dev/shot_window.sh     Screenshot one Zenith window with transparency (Settings, panel, HUD)
Tests/                   IslandCoreTests (XCTest + Swift Testing), ProvidersTests
docs/decisions/          ADRs, one per milestone or significant decision (0001–0019)
docs/releases/           Release notes per version
PLAN.md                  Product and engineering plan (states, budgets, roadmap)
design.md                Design language: shape, colour, type, motion, components
setup.md                 Build-from-scratch prompt and environment setup
INSTALL.md               End-user install guide
```

## Build, run, test

```bash
brew install xcodegen          # once
xcodegen generate              # after editing project.yml or adding/removing files
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Debug -derivedDataPath build/dd build
open build/dd/Build/Products/Debug/Zenith.app
xcodebuild -project Zenith.xcodeproj -scheme Zenith -derivedDataPath build/dd test
```

- Only one Zenith runs at a time. A second launch quits itself, unless it was opened from a disk image, in which case it replaces the running copy. Quit the running one (`pkill -x Zenith`) before launching a build. That guard goes by bundle id, so the renamed copies the picture scripts make don't trip it: they must be quit and deleted afterwards (the scripts do), and `pgrep -x Zenith` won't show them. Look for island windows instead when two seem to be running.
- **Signing.** Public and source builds are ad-hoc signed (`Config/Signing.xcconfig`). macOS ties the Accessibility grant to the signature, so ad-hoc rebuilds lose it. For a stable local identity, create the git-ignored `Config/Local.xcconfig` and `Config/Local.requirements` (instructions are in `Config/Signing.xcconfig`). **Never commit those two files.**
- **Releases.** Run `Tools/release/make_dmg.sh`. With a Developer ID it signs, notarizes and staples. Without one it makes a "friends" build signed with the local identity, so permissions survive updates. It fails if `get-task-allow` leaks into Release. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `project.yml`, write `docs/releases/<version>.md`, then publish to the **public** repo with `gh release create --repo Redfox-OSS/Zenith`, attaching the DMG and its `.sha256` (see "Releasing (checklist)").

## Architecture in one page

**Windows** (all non-activating `NSPanel`s above the menu bar):

| Window | Purpose |
|---|---|
| Sensor | The notch rect. Hover/click detection; always present |
| Ears | The compact width while compact, so the ears and bubbles are clickable |
| Stage | Fixed at the largest panel size plus spring headroom, never resized per frame. Draws the island (CAShapeLayer) and hosts SwiftUI content. Ignores the mouse unless open |
| Catcher, drop strip | Shown only during a file drag, so drops land even over full-screen apps |

With "Keep the island still during Space switches" on (`pinnedSpace`), the sensor, ears and stage live in a private SkyLight space, above every normal window whatever its level. Drops can't reach that space, which is why the catcher exists. **While the catcher is up, no other Zenith window may take the mouse** (`capturesMouse`, `sensorsYield`): if one does, the file falls through to the app behind. Test drag changes with the setting on and off (`Tools/dev/drop_probe.sh`).

**States** (`IslandStateMachine`): `dormant` (inside the notch), `compact` (ears), `peek` (alerts and HUDs widen the island at notch height), `expanded` (panel). Every state is an `IslandShapeSpec`: body width, height, corner radius and shoulder radius. `IslandPathBuilder` emits the same 14 path elements for every spec, so Core Animation interpolates any two natively.

**Morph engine:** `CASpringAnimation` on the shape's path, run in the render server, so the app does almost no work per frame. Retargeting mid-flight carries the momentum over. The springs are `MotionTokens` (`islandExpand` 0.34 s / ζ 0.80, `islandCollapse` 0.36 / 0.80, `islandPeek` 0.32 / 0.72, `hoverLift` scale 1.075). When collapsing, the ears wait until the shape is back at the notch.

**Activities:** providers call the `ActivitySink` (`IslandCoordinator`): `upsert`, `end`, `peek(_:duration:)`, `showLevel`. `ActivityArbiter` picks the primary by priority (`critical > hud > call > timerEnding > media > ambient`, with `idle = -1` never shown as a bubble). Up to two more show as side bubbles. An `Activity` carries title, subtitle, symbol, trailing text or symbol, progress, tint, artwork, media state, level, share state, action title and a 5-way `ActivityTint`.

**Compact ears:** each ear is at least 40 pt and grows to fit its text: 8 pt clear of the camera, 10 pt from the outer edge, at most 100 pt (`IslandLayout.compactEar(fittingText:)`). Within one activity an ear only grows, so a countdown never makes the menu bar jump.

**Open panel:** a fixed width of 440 pt, content-sized height, capped at `IslandLayout.expandedSize` (640 × 300). The camera band at the top has the clock and a Home/Tray switch to the left of the camera and the battery to the right. Each side is limited to the ear width, so nothing hides under the camera. Pages (`PanelPages.list`) are the live activities plus the calendar. Swipe sideways or use the page dots to switch. The file tray is reached only through the switch beside the time.

**Materials:** `IslandMaterial` is Black, Glass or Blur. An `NSVisualEffectView` behind the surface is masked by a follower of the morph path, with a gradient tint mask. It shows only while the panel is open.

**Now Playing:** since macOS 15.4, MediaRemote only answers Apple-signed processes. `libZenithNowPlaying.dylib` is loaded into `/usr/bin/perl` (`nowplaying.pl`) and streams JSON over a pipe. It runs only while Now Playing is on, and restarts with backoff if it dies (ADR 0002).

**HUD:** a `CGEventTap` media-key tap (needs Accessibility) replaces the system volume, brightness and keyboard-backlight pop-ups. Keys Zenith can't handle pass through to macOS.

**Activity API:** a Unix socket at `~/Library/Application Support/Zenith/zenith.sock` (folder 0700, socket 0600, `getpeereid` check). Messages are newline-delimited JSON with ops `upsert`/`show`, `peek`, `end`, `claude` and `subscribe`. API activity ids are prefixed `api.`. An upsert's `action` puts a button on the open card, and every API activity has a × on hover (`Activity.dismissible`). A press or a removal is sent as an `ActivityEvent` line to every client that subscribed, which keeps its connection (ADR 0016). The `zenith` CLI wraps it (`zenith watch` prints events). Claude Code hooks map `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `Stop` and `SessionEnd` to activities (`ClaudeSessions`).

**Phone sharing** (ADR 0019, off by default): `ShareProvider` upserts one activity, `share`, whose `ShareState` drives `ShareCard`.
- **Phases:** `choose` (phones that show their name, QR code, Refresh) or `scan`, then `waiting`, `sending`, `sent`; for a file from a phone `offer`, `receiving`, `received`; or `failed`. The code never comes up by itself: the maintainer asked for that.
- **It opens the island itself** (`IslandCoordinator.present`, `IslandEvent.attention`) and keeps it open while `ShareState.holdsOpen`. `settle` closes it when the pointer is elsewhere.
- **`ShareProvider` is on the main actor; `QuickShareCore` calls back on its own queues.** Every callback hops through `ShareProvider.main` and checks that its sender or receiver is still the current one.
- **Three more ways in:** the Share menu extension (`ShareExtension`, a named pasteboard plus `zenith://send`), the "Send with Zenith" service (`AppDelegate.sendFiles`), and the menus. With sharing off they open its Settings page.
- **What a phone tells us:** nothing but "a phone" until it scans, unless its receive screen is open and it shows its name. An offer has names, sizes and kinds, never a preview. Don't design around more than that.

**Preferences:** `ZenithPreferences.shared` (`@Observable`, backed by UserDefaults). Each property saves itself in `didSet`. Integer and Bool readers accept strings, so launch arguments like `-pomodoroFocus 50` work.

## Debug and screenshot flags

Pass these as launch arguments (`open -n Zenith.app --args -Flag VALUE`). Most are DEBUG-only.

| Flag | Effect |
|---|---|
| `-ZenithAllowCapture YES` | Lets screenshots and screen recordings see the island (it is hidden from capture by default) |
| `-ZenithDemo YES` | Sample activities (used by the perf gate) |
| `-ZenithNoProviders YES` | Bare surface, no providers (perf isolation) |
| `-ZenithPreviewExpanded YES`, `-ZenithPreviewFlip N`, `-ZenithPreviewPeek oppo\|wired\|…`, `-ZenithPreviewLevel 0.62`, `-ZenithPreviewTray YES`, `-ZenithPreviewCalendar…` | Open states for screenshots |
| `-ZenithTimer N`, `-ZenithPomodoro YES` | Start a timer or a Pomodoro |
| `-ZenithOpenSettings YES -ZenithSettingsTab utilities` | Open Settings on a page (`general`, `appearance`, `live`, `hud`, `calendar`, `system`, `phone`, `utilities`, `integrations`, `about`) |
| `-ZenithShowInstall YES`, `-ZenithShowWelcome YES` | Show the move or welcome step |
| `-ZenithPreviewShare looking\|none\|choose\|scan\|waiting\|sending\|sent\|offer\|receiving\|received\|failed` | One phone sharing state from sample data (`-ZenithPreviewShareFile <path>` for its picture) |
| `-ZenithPicture <path>` | The island draws itself to a file, then Zenith quits |
| `-ZenithShareTest YES`, `-ZenithSharePick <name>`, `-ZenithShareSend "a\|b"`, `-ZenithShareName <name>` | Phone sharing tests: accept offers, write the code's link to `/tmp/zenith-share-qr.txt`; send only to a phone with exactly that name; send files at launch; announce another name |
| `-ZenithDragTrace YES` | File-drag tracing to `/tmp/zenith-drag.log` |
| `-ZenithOutline YES`, `-ZenithDebugOverlay YES` | Draw the shape outline and the debug overlay |
| `-ZenithBenchmarkCycles N -ZenithBenchmarkIntervalMs MS` | Morph benchmark driver (perf tools) |

The island is hidden from screen capture, so screenshots need `-ZenithAllowCapture YES`. Screenshots also show the pixels under the hardware notch: content that looks fine in a screenshot can still sit under the camera on a real screen. Check geometry against `layout.notch`, not by eye.

## Releasing (checklist)

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `project.yml` **twice, for the app and for `ZenithShare`**, then run `xcodegen generate`.
2. Write `docs/releases/<version>.md` (what's new, installing, requirements). Link install help to `INSTALL.md#opening-it-the-first-time`.
3. Build, run the tests and the perf gate. If the dormant number misses, A/B it against the previous release's DMG before blaming the change (see ADR 0014).
4. Run `Tools/release/make_dmg.sh` **on the maintainer's Mac**: the stable signing identity is in its keychain. Mount the DMG and check the window, the signature (`codesign -dr -`) and that there's no `get-task-allow`.
5. To try it as a user would, copy the DMG to `~/Downloads` and mark it quarantined (`xattr -w com.apple.quarantine "0083;$(printf %x $(date +%s));Safari;" <dmg>`).
6. Commit and push this (private) repo. Then run `Tools/release/publish_public.sh <version> --dry-run` and, if the listed changes look right, rerun without `--dry-run`. It mirrors `INSTALL.md`, `docs/images`, `docs/media` and the release notes into a local clone of the public repo (`~/debz/Zenith-public`, cloned if missing), refuses to continue if source-only wording or code is in it, pushes, and runs `gh release create v<version> <dmg> <dmg>.sha256 --repo Redfox-OSS/Zenith --latest`. The public `README.md` is hand-maintained: edit it in that clone first when features changed. Releases are never created on the private repo.
7. Download it through `https://github.com/Redfox-OSS/Zenith/releases/latest/download/…` and compare the SHA-256.
8. Install that DMG on the maintainer's Mac when asked: export `dev.debz.zenith` first, compare it afterwards, and check the Spotify login is still there. Then remove development copies (`pluginkit -r` the extension, `lsregister -u` the app, delete the build products), or the Share menu, the service and the login item may point at one of them.

## Screenshots

- The island hides from capture: launch with `-ZenithAllowCapture YES`.
- Capture Zenith's own window (`Tools/dev/shot_window.sh`), not a screen region. You get a transparent background, no private desktop content, and an island shape that's visible even on a dark menu bar.
- Use `-islandMaterial black` for README images (Blur turns grey without a backdrop).
- Previews and peeks are short-lived: tune the delay or take a burst. A locked screen makes capture fail.
- For Now Playing, play the test track: `swiftc -O Tools/perf/nowplaying_player.swift -o /tmp/npplayer && say -o /tmp/clip.aiff Zenith && /tmp/npplayer /tmp/clip.aiff 60 &`.

## Conventions

- **Code style.** Small types, `@MainActor` for UI and providers, `nonisolated` pure helpers. Comments explain *why*, and cost notes sit at the top of providers ("one wakeup a second while visible").
- **Design.** Follow `design.md`. Use `IslandTokens` (colour, font, spacing, glyph sizes) and `MotionTokens`, and don't hard-code values those already cover. Panels start from the smallest form that works.
- **Copy.** Plain and short. British spellings in docs ("colour", "behaviour"), US in API names.
- **Decisions.** Add an ADR in `docs/decisions/NNNN-*.md` for anything with trade-offs or measurements.
- **Tests.** New pure rules get tests in `Tests/IslandCoreTests`. Swift Testing (`@Test`, `#expect`) for new suites. Compare CGFloat results with `CGFloat(…)` literals.
- **Commits.** One topic per commit, imperative summary. Never commit `Config/Local.*`, build output or secrets. Commits carry only the maintainer's name, in both repos: no `Co-Authored-By` and no mention of an AI tool.
- **Testing on a real screen.** Notch sizes differ (13"/15" Air, 14"/16" Pro, any scaling). Geometry comes from `NSScreen.auxiliaryTopLeftArea`/`auxiliaryTopRightArea` and `safeAreaInsets`. Never hard-code a notch width.

## Gotchas

- `NSScreen.auxiliaryTopLeftArea`/`auxiliaryTopRightArea` define the notch. If they are missing, the island becomes a floating pill.
- Changing `IslandLayout` must go through `surface.setPanel(layout:)` / `setCompactEar(layout:token:)` / `update(layout:state:)`. Paths are cached per state, and a morph never builds a path.
- Don't resize the stage window per frame; it's fixed on purpose.
- File drags: the stage is in the SkyLight space, so drops need the catcher window, and Dock or full-screen drags need the drop strip. `DragWatcher` polls only while a mouse button is held.
- Synthetic drags (scripted mouse) release early; test drags by hand.
- **SF Symbol repeating effects run in the app, not the render server:** one small `.variableColor` took 19 % CPU. Loop with a `CAAnimation` on layers instead (see `PhoneWaves`).
- **Core Image keeps about 5 MB** once loaded. `QRCode` exists so that nothing needs it.
- **Reuse one buffer for streams.** Building each network frame from scratch left 20 MB of holes in the heap after a transfer; it looks like a leak and isn't (`vmmap -summary`, "Malloc Small (empty)").
- macOS asks for Local Network access per app and can't be asked for the answer. Without it both the search and our own announcement silently do nothing. `ShareProvider` looks for its own service id, not its name: other apps can use the same one.
- New Share menu entries stay off until enabled in System Settings (`pluginkit -e use -i dev.debz.zenith.share` in development). Services need no such step.
- **Test codes are live.** A phone nearby can scan one off the screen and get the test file. Use `-ZenithSharePick` where a test doesn't need the code.
- A pretend phone proves the protocol, not phones. Before a release that touches sharing, send and receive with a real one.
- `screencapture` needs a permission the shell usually lacks; `-ZenithPicture` doesn't.
- `CATextLayer` text frames need the measured width plus 1 pt, or the text truncates.
- Measure idle CPU only on an untouched Mac. Any keyboard or mouse use shows up as dormant CPU (global monitors, hover).
- `xcodebuild` sometimes prints `error: the following command failed with exit code 0 but produced no further output`. That is noise from the App Intents metadata step.
