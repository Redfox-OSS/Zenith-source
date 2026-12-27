# Installing Zenith

Zenith is free and open source. It takes about a minute to install, including one extra click macOS asks for the first time.

**Requirements:** macOS 15 Sequoia or later. It's best on a MacBook with a notch (13", 14", 15" or 16"); other Macs get a small island in the middle of the menu bar.

## 1. Download

Get `Zenith-<version>.dmg` from the **[latest release](https://github.com/Redfox-OSS/Zenith/releases/latest)**.

Optional: check the download against the SHA-256 listed on the release page.

```bash
shasum -a 256 ~/Downloads/Zenith-*.dmg
```

## 2. Move it to Applications

Open the DMG. Drag **Zenith** onto **Applications**, as the arrow shows.

<p align="center"><img src="docs/images/install-dmg.png" width="560" alt="The Zenith disk image window: Zenith on the left, an arrow, Applications on the right, and the Open Anyway hint below"></p>

If you double-click Zenith inside the DMG instead, that's fine too. Once it's allowed to open (step 3), it offers to **Move to Applications**, ejects the disk image and reopens from there.

<p align="center"><img src="docs/images/install-move.png" width="360" alt="Move Zenith to Applications window with a Move to Applications button and Not Now"></p>

## 3. Opening it the first time

Zenith isn't notarized by Apple (that needs a paid developer account), so the first time you open it, macOS says:

> Apple could not verify "Zenith" is free of malware that may harm your Mac or compromise your privacy.

1. Click **Done**. Don't click *Move to Trash*.
2. Open **System Settings › Privacy & Security** and scroll down to **Security**.
3. Next to **"Zenith" was blocked to protect your Mac**, click **Open Anyway**.
4. Click **Open Anyway** again in the confirmation, then use Touch ID or your password.

<p align="center"><img src="docs/images/open-anyway.png" width="560" alt="System Settings › Privacy & Security, Security section: “Zenith” was blocked to protect your Mac, with an Open Anyway button"></p>

The Open Anyway button only appears for about an hour after macOS blocks the app. If you don't see it, open Zenith again and go straight back to Privacy & Security.

**Prefer Terminal?** This removes the download flag and skips the dialog:

```bash
xattr -dr com.apple.quarantine /Applications/Zenith.app
```

## 4. Welcome

A short welcome window appears.

<p align="center"><img src="docs/images/install-welcome.png" width="360" alt="Welcome window: rest the pointer on the notch, Open at login switch, Allow button for volume and brightness"></p>

- **Rest the pointer on the notch** to open the island. Swipe sideways to switch pages; right-click for timers.
- **Open at login** is on, so Zenith starts with your Mac.
- **Volume and brightness in the island** is optional. It needs Accessibility, which macOS asks for when you click **Allow…**. Turn Zenith on in that list, then come back.

Click **Done**. The window flies up into the notch and the island says hello. Zenith lives in the notch and the menu bar (the capsule icon); there's no Dock icon. Settings are in that menu.

## Permissions

Zenith asks only when you turn a feature on, and never asks for Screen Recording.

| Feature | Permission |
|---|---|
| Island, Now Playing, battery, camera and mic indicator | none |
| Replacing the volume and brightness pop-ups | Accessibility |
| AirPods and headphones | Bluetooth |
| Phone sharing (opt-in) | Local Network |
| Music and Spotify controls | Automation |
| Calendar events (opt-in) | Calendars |
| File tray, after a relaunch, for files kept from Desktop, Documents or Downloads | Files and Folders (once per folder) |

## Updating

Download the new DMG and install it the same way. Zenith replaces the old copy for you: it quits the running one and moves the old app to the Trash only once the new one is in place.

macOS asks you to **Open Anyway** once more for each new download. Your settings and permissions, including Accessibility, carry over, because every release is signed with the same certificate.

## Uninstalling

1. Quit Zenith from its menu-bar menu (**Quit Zenith**).
2. Move **Zenith** from Applications to the Trash.
3. Optional: remove its settings and its login item.

```bash
defaults delete dev.debz.zenith
```

Then remove Zenith from **System Settings › General › Login Items** if it's still listed. If you installed the Claude Code hooks, remove them first in **Settings › Integrations**.

## Troubleshooting

| Problem | Fix |
|---|---|
| "Zenith is damaged and can't be opened" | The download flag is stuck. Run the `xattr` command above, then open Zenith again. |
| No Open Anyway button | It shows for about an hour after a blocked open. Open Zenith again, then go to Privacy & Security. |
| Nothing appears at the notch | Zenith hides in full-screen apps, Mission Control and games. Check that the capsule icon is in the menu bar, and that the screen has a notch or the menu bar is visible. |
| Volume and brightness still show the macOS pop-up | Give Zenith Accessibility in **System Settings › Privacy & Security › Accessibility**. If it's already on, turn it off and on again. |
| Doesn't start at login | Turn it on in **System Settings › General › Login Items**, or in Zenith's Settings › General. |
| "Couldn't move Zenith" | Drag Zenith from the DMG into Applications yourself. On accounts that can't write to Applications, Zenith installs into `~/Applications` instead. |

Still stuck? [Open an issue](https://github.com/Redfox-OSS/Zenith/issues) with your macOS version and Mac model.
