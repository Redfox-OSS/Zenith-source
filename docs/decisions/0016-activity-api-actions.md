# ADR 0016 · Buttons on API activities, a × to remove them, and events back to the client

Status: proposed (2026-12-02).

## Context

Built-in activities already have a button on their open card (a timer's Stop, Keep Awake's Turn Off). API activities couldn't have one: the API was one-way, and Zenith hangs up as soon as a line ends. A script that shows a running clock can't be paused from the island, and PLAN §6.6 lists actions for the API, including an Approve/Deny question that returns the choice.

The person also had no way to remove an API activity. One shown without a TTL, by a script that then died or forgot to end it, stayed until Zenith quit. Swiping up hides the front activity only until it updates, so it doesn't help with one that keeps updating, and isn't discoverable.

## Decision

### The button

`upsert`/`show` take an optional `action`: the button's title, trimmed and capped at 16 characters (`ActivityMessage.maxActionLength`). It maps to the existing `Activity.actionTitle`, so the card draws it exactly as it draws built-in buttons, with the same VoiceOver label. One button per activity, as the card has room for one; a client that wants Pause and Resume changes the title. A peek has no card, so it ignores `action`.

### The ×

Every activity a client shows with `upsert`/`show` is dismissible (`Activity.dismissible`, set when the message is parsed): the person can always remove what a script put there, so there's no field to opt out. While the pointer is on the open card, a × shows on the glyph's corner. It's the file tray's ×, now one `RemoveButton` for both. VoiceOver users get a "Remove" action on the card instead, as they can't hover. Pressing it ends the activity, exactly like an `end` message, and sends `dismissed` to subscribers. Built-in activities, Claude Code sessions and builds have no ×: Zenith runs their lifecycle and they keep their own controls.

### Events: a subscribed connection

A client sends `{"op":"subscribe"}` and keeps the connection. Zenith answers `{"event":"subscribed"}` and then writes one JSON object per line:

```
{"event":"action","id":"focus","action":"Pause"}
{"event":"dismissed","id":"focus"}
```

- **`dismissed`** means the person removed it. A client that keeps updating the activity should stop, or its next update brings it back. When to show it again is up to the client.
- **Ids are the client's own**, without the `api.` prefix. `action` is the title the button had when it was pressed, so a client can act on what the person saw (pause on "Pause") rather than toggle blindly. An activity that ended has no title, and the field is left out.
- **Every subscriber gets every event.** Ids are the client's namespace already; a filter can come later as an optional field without changing this.
- **A subscribed connection also takes messages**, so a long-lived client can upsert and listen on one socket.
- **Feature detection:** an older Zenith answers `subscribe` by closing the connection (unknown op). A client that sees `subscribed` knows events work.
- **Extensible:** clients ignore events and fields they don't know, so later events (a card tap, say) don't break them.
- **CLI:** `zenith show … --action Pause`, and `zenith watch` prints events until Zenith closes the connection.
- **Not sent:** an activity ending through `end` (the client did it) or its TTL (the client chose it).

Other transports were rejected:
- **A command to run on press:** Zenith would run whatever a socket client named.
- **A callback URL:** every client would need an HTTP server, and shell scripts couldn't use it.
- **One connection per activity:** a CLI upsert can't keep its connection, and the button would vanish with it.

### Keeping the island safe from clients

- **Never blocks:** writes are non-blocking with `SO_NOSIGPIPE`. A client that's gone, or so far behind that its socket buffer is full (a short write), is dropped instead of waited for.
- **Reads are bounded:** at most 64 KB per wake, so a client that never stops writing can't hold the main thread; the source fires again for the rest. A line longer than 64 KB drops the client, as one-shot clients are cut off at 64 KB.
- **Half-closed isn't gone:** `nc` stops sending when its input ends and keeps reading. End of input therefore only stops the read source, and a zero-byte send tells a half-closed client (it succeeds) from a closed one (`EPIPE`, dropped at once). Measured on macOS 26 and covered by a test. A client that goes away after half-closing can't be seen without a write, so it is dropped at the next event, or when a new client subscribes (every subscriber gets the zero-byte check first).
- **Bounded:** at most 8 subscribers (`ActivityServer.maxSubscribers`). When all 8 are still connected, a new one replaces the oldest. Rejecting it instead would let a client that never leaves lock out every later one. Either way any process of the same user could crowd out a listener, as it could already quit Zenith; the socket's permissions are the security boundary.
- **Same rules as before:** the socket's permissions, the `getpeereid` check and the `api.` namespace are unchanged, and one-shot clients are still hung up on as soon as their line ends. Turning the API off closes every subscriber.

## Cost

Nothing at rest. A subscriber adds one read source that wakes only when that client writes (a half-closed one is suspended), and a press writes one short line per subscriber. No timers, no polling. The price of not polling: a half-closed client that leaves keeps its descriptor until the next event or subscribe.

## Not done

- A press with no subscriber does nothing (it's logged). The button still shows, because the client that upserts may not be the one that listens.
- Approve/Deny questions (two buttons and a reply) need a card with two buttons. They can use the same events.
