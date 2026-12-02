# ADR 0017 · Spotify "Up next"

Status: accepted (2026-12-02).

## Context

The player card shows the current song. People asked for the songs coming after it. macOS gives Zenith nothing for this: MediaRemote has no queue, and Spotify's AppleScript dictionary only has the current track, shuffle, repeat and the track link.

## Decision

Read the queue from Spotify's Web API (`GET /v1/me/player/queue`).

- **Sign-in.** OAuth Authorization Code with PKCE, so there is no client secret to ship or leak. Scopes: `user-read-playback-state`, `user-read-currently-playing` (read only).
- **Your own Spotify app.** Zenith is open source and Spotify limits each app's users, so a shared Client ID wouldn't scale. In Settings › Integrations the person pastes the Client ID of a free app they create at developer.spotify.com. The Client ID is public, so it lives in preferences.
- **Redirect.** A loopback address, `http://127.0.0.1:47321/callback` (Spotify requires an IP literal for local apps). A listener bound to the loopback interface only starts when Connect is pressed, serves a single `/callback`, and closes after it or after 3 minutes. `state` is checked.
- **Tokens.** The refresh token is kept in the Keychain; the access token only in memory. A rejected refresh (revoked, or a changed Client ID) signs out.
- **Cost.** One request when the track changes while Spotify is the player (after 400 ms, so Spotify has moved on) and one when the panel opens. Nothing runs while idle, while another app plays, or when disconnected. A 429 backs off for `Retry-After`. No polling.
- **UI.** A list glyph beside shuffle and repeat swaps the scrubber and transport for the next 2–3 songs, so the panel doesn't change size (it is already near its height cap). Tapping a song presses Next once per song up to it, 180 ms apart, through the existing Now Playing command.
- **Off switch.** "Show Up next in the player" in Settings; off stops all requests.

## Consequences

- Needs a setup step (a Spotify app and a sign-in) that the rest of Zenith avoids. It is opt-in and hidden until connected.
- Spotify's developer rules may change who can create apps or which endpoints they can call. A refused request shows as an error in Settings and never affects the player.
- The Web API queue holds the next ~20 songs; Zenith shows up to 3.
- Pure parts (queue parsing, PKCE, callback and URL building) are tested in `Tests/ProvidersTests/SpotifyQueueTests.swift`. The network and browser steps were not run against a live Spotify account in this change.
