# ADR 0019 · Phone sharing: files to and from Android phones

Status: accepted (2026-12-27).

## Context

Android phones share files with Google's Quick Share. Google has no Mac app, and AirDrop only reaches the newest phones. The notch is already where files are dropped.

## Decision

Zenith speaks Quick Share over Wi-Fi itself. Nothing is installed on the phone.

- **Engine:** `Packages/QuickShareCore`, a package of its own with no Zenith types in it, so it can be published separately. It started from the public-domain protocol notes and `.proto` files credited in its README. `fakephone` in it stands in for a phone.
- **Sending needs a code.** Phones answer only after a Bluetooth signal macOS can't send, or after scanning a QR code. The code holds a key made for that one send, and Zenith connects only to the phone that proves it scanned it.
- **Two faults worth knowing** if this breaks: the byte before the key must be 2 or 3 depending on the key (always 2 gives the phone a wrong key half the time), and a phone that is already on the network *updates* its mDNS record when it scans, so changed records count, not only new ones.
- **Phones with a name come first.** Some announce it (seen with a OnePlus 13 on its receive screen; a Galaxy S23 set to Everyone still hid its own). The card opens on them as tiles and keeps looking for as long as it is up, with **QR code** and **Refresh** beside them. The code never comes up by itself: a first version switched to it after 1.3 s, before a phone whose receive screen had just been opened could appear. A phone that hides its name is never listed, because it could be anyone's. Picking one sends without a code, so the phone always asks its owner.
- **Receiving always asks.** The offer holds only names, sizes and kinds, so there is no picture before Accept. The PIN on both screens is the check. Names from the phone are cleaned, a file is written under a hidden name and renamed only when whole, an existing file is never replaced, and macOS is told it was downloaded.
- **One grid does everything:** the code's 45 × 45 squares (border included) turn into the file's picture as it sends. An incoming file fills the same grid with plain squares and becomes the picture at the end. `PixelGrid` is two images and a 45-pixel mask, so an update costs one tiny bitmap.
- **The island opens and stays open by itself** (`IslandEvent.attention`, `ShareState.holdsOpen`) while there is a code to scan or an offer to answer: the person is holding a phone, not the pointer. It comes out over full-screen apps for this, as it does for a file drag.
- **An unscanned code steps aside** for an incoming file and comes back after it, still valid.
- **Off by default.** Turning it on is what makes macOS ask for Local Network access. macOS has no way to ask whether that was allowed, so Zenith looks for its own announcement: finding it means yes, a policy error means no.
- **Finder's right-click menu:** "Send with Zenith" is a macOS service, handled in the app itself; it needs no switching on.
- **Share menu:** `ShareExtension` hands files to the app over a named pasteboard and opens `zenith://send`. The link carries nothing, so a web page can't pick files with it. macOS leaves new entries off until the person turns them on; Settings says where.

## The drop that fell through

With "Keep the island still during Space switches" on, the panel lives in a private Space above everything, and macOS never delivers drops there. The catcher window from ADR 0013 takes them, but the panel stopped ignoring the mouse once the pointer was over it and hid the catcher, so files landed on the desktop. While the catcher is up, every other Zenith window now ignores the mouse. `Tools/dev/drop_probe.sh` asks the window server who would get the drop, with the setting on and off.

## Cost

- At rest with phones able to find this Mac: one listening socket and an mDNS record that macOS's own responder answers for. No polling, no timers.
- Searching for phones runs only while a code is up, and for 8 s after the feature is turned on.
- `QRCode` is our own 130 lines: Core Image kept 5 MB in memory for one small grid.

## Not done

- No resuming: a dropped transfer starts again.
- No "always accept from my phone": a name proves nothing, and phones that hide it send none.
- The Share menu takes files, not links. Links and text from the phone are copied to the clipboard.
- Wi-Fi only. The phone and the Mac must be on the same network.
