# ADR 0018 · Lyrics in the player

Status: accepted (2026-12-02).

## Context

The player card shows the song, the scrubber and the controls. People asked for the words, a few lines at a time, without opening anything. macOS gives Zenith no lyrics for any player.

## Decision

Show three lines under the song: the one just sung (dim), the one being sung (bright) and the one coming (dim). They follow the song by themselves.

- **Source.** LRCLIB (lrclib.net): free, no account, no key, and it returns timed (LRC) lyrics. One `get` by title, artist, album and length; if that misses, one `search` by title and artist, taking the first result with timed lyrics within 3 s of the song's length. Plain, untimed lyrics are not shown.
- **Opt-in.** "Lyrics in the player" in Settings › Now Playing, off by default, because the song's title, artist, album and length leave the Mac. Nothing is requested while it is off.
- **Cost.** One request when the song changes (once the player has reported its title, artist and length). Answers are kept in memory for the last 30 songs. Failed lookups are not remembered.
- **Redraws.** The view is a `TimelineView` whose schedule lists the moments the lines change, so it wakes once per line while the panel is open and playing, never while paused or closed. No `Timer`, no per-second tick.
- **Space.** The panel is 54 pt taller while the setting is on (like the volume slider), and the largest panel (`IslandLayout.expandedSize`) went from 240 to 300 pt so the tallest case (volume slider, lyrics, page dots) still fits. A song with no timed lyrics shows a quiet "No synced lyrics" in that space. "Up next" replaces the scrubber and controls as before and hides the lyrics while it is open.
- **Pure parts.** LRC parsing (several stamps per line, `[offset:]`, metadata tags) and the three-line window are in `IslandCore/Lyrics.swift`, tested in `LyricsRulesTests`; request building and response matching are tested in `LyricsProviderTests`.

## Consequences

- Browser video and anything without an artist or length gets no lyrics.
- Lyric timing comes from the community catalogue and can be a beat off for some songs. There is no per-song nudge yet.
- The network step was not run against the live service in this change, and the panel was not checked by eye on screen.
