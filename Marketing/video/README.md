# Zenith product video

A 56-second film made entirely in code with [Remotion](https://www.remotion.dev) (React → MP4). It uses no footage or screen recordings, and its soundtrack is synthesised in code too. A generic laptop opens on a dark stage, the screen wakes, and the camera moves in to the notch. The island then works through Now Playing (the player with timed lyrics, then Up next from Spotify), the volume and brightness HUD, AirPods connecting, a timer, a file dropped into the tray, the calendar, an Android Studio build and an Xcode build, and a Claude Code session (working, needs you, done). The camera pulls back to an end card.

There's a second film, **A day with Zenith** (34.5 s, compositions `ZenithDay` and `ZenithDaySquare`). It has no laptop and no camera moves. The island hangs from the top edge of a full-bleed sky while a clock races from dawn to night. Each feature appears at the hour it would in real life, with a headline on the dark horizon below. It lives in `src/day/` (`timeline.ts` holds its times, clock and headlines; `Sky.tsx` holds the sky, sun, moon and stars). It replays the launch film's panels at its own times with `shifted()`. Render it with `npm run render:day`, and rebuild its soundtrack with `npm run music:day`. Each chapter starts on a bar line of the 96 BPM track.

This folder is self-contained: it has its own `package.json` and doesn't touch the app build.

## Render

You need macOS (for the SF Pro fonts) and Node 18 or later. Remotion downloads its own headless Chrome and ffmpeg on first run.

```sh
cd Marketing/video
npm install
./scripts/prepare-fonts.sh   # copies SF Pro and SF Pro Rounded from /System/Library/Fonts into public/fonts
npm run render               # both cuts
```

Output goes to `out/`, which is git-ignored:

| File | Composition | Size |
|---|---|---|
| `out/zenith-1080p.mp4` | `Zenith` | 1920 × 1080, 60 fps |
| `out/zenith-square.mp4` | `ZenithSquare` | 1080 × 1080, 60 fps |
| `out/zenith-day-1080p.mp4` | `ZenithDay` | 1920 × 1080, 60 fps |
| `out/zenith-day-square.mp4` | `ZenithDaySquare` | 1080 × 1080, 60 fps |

You can also render one cut at a time with `npm run render:wide` or `npm run render:square`, or call Remotion directly: `npx remotion render Zenith out/zenith-1080p.mp4`. On an M-series Mac each cut takes a few minutes.

To scrub through the film and tweak it live, run `npm run studio`. For a single frame, run `npx remotion still Zenith out/frame.png --frame=600`.

The soundtrack is `public/music.m4a`. To change it, edit `scripts/compose-music.mjs` and run `npm run music` (it needs ffmpeg). The track is 96 BPM, and its first downbeat lands at `T.music` (7.1 s), so if you move the edit, move the music's `DROP` and `OUTRO` with it.

Apple's fonts can't be redistributed, so `public/fonts/` is git-ignored. `prepare-fonts.sh` copies them from your own Mac for local renders.

## How it's built

| File | What it does |
|---|---|
| `src/timeline.ts` | Every time in the film, plus the captions. Change the edit here. |
| `src/Film.tsx` | Camera (orbit, dolly in, pull back), captions, end card |
| `src/scene/Laptop.tsx` | The laptop in CSS 3D: deck, keys, trackpad, hinged lid. It has no logo or marks. |
| `src/scene/Screen.tsx` | Wallpaper, menu bar, pointer and the dragged file |
| `src/island/islandPath.ts` | A line-for-line port of `IslandPathBuilder`: concave shoulders and continuous-curvature corners, always 14 path elements |
| `src/island/Island.tsx` | The island's beats. Each beat springs from wherever the last one had got to. |
| `src/island/panels.tsx` | Each panel's content, laid out to the app's numbers |
| `src/island/tokens.ts` | Colours, type, spacing and spring tokens |
| `src/island/spring.ts` | Closed-form springs (response and damping ratio, as in `MotionTokens.swift`) and easing curves |
| `scripts/compose-music.mjs` | The soundtrack: pad, bass, drums, arps and bells, synthesised sample by sample and written to WAV |

The island follows the app's own values:

- **Shapes:** the four-number spec from `IslandLayout`, on a 185 × 32 pt notch.
- **Springs:** `islandExpand` 0.34 s / 0.80, `islandCollapse` 0.36 s / 0.80 and `islandPeek` 0.32 s / 0.72. Hover lift is 1.075 about the top centre.
- **Content:** panel content enters with `contentEnter` and leaves in 120 ms.
- **Visual details:** music bar keyframes, panel layouts, colours and type come from `design.md`, `Tokens.swift` and the SwiftUI views.

The screen is laid out in points and drawn at 2.5 px per point (CSS `zoom`), so the type stays sharp in the close-up.

## Changing it

- **Copy:** edit `CAPTIONS` in `src/timeline.ts`. Keep captions short and plain, in British English.
- **Song text:** the lyrics, song titles and artists in the film are made up. Never use real lyrics or real song names.
- **Timing:** move the times in `T`. The pointer, island and captions all read from there.
- **App changes:** if the app's look changes, update `tokens.ts` or the relevant panel in `panels.tsx` to match `design.md`.
- **Naming:** never name other notch apps anywhere in this folder.
