# Building Zenith from source

Two ways to build: paste one prompt into a coding agent, or follow the steps yourself. Either way you end up with Zenith built from this repository and running on your Mac.

**You need:**
- A Mac on **macOS 15 Sequoia or later**. Apple silicon or Intel both work; a MacBook with a notch shows Zenith at its best.
- **Xcode 26 or later** from the App Store. Open it once so it installs its components.
- **[Homebrew](https://brew.sh)**, for XcodeGen.

About 10 minutes, most of it the first build.

## Option A: paste this into your coding agent

Works with Claude Code, Codex, Cursor or any agent that can run shell commands on your Mac. Paste the whole block:

````text
Build and run Zenith, a native macOS notch app, from source on this Mac. Work step by step and stop to tell me if anything fails; don't work around errors silently.

1. Check the toolchain:
   - `sw_vers -productVersion` must be 15.0 or later.
   - `xcodebuild -version` must be Xcode 26 or later. If xcodebuild points at the Command Line Tools, tell me to run `sudo xcode-select -s /Applications/Xcode.app` myself (it needs my password); don't run sudo.
   - `brew --version`. If Homebrew is missing, stop and point me to https://brew.sh.
2. Install XcodeGen if it's missing: `brew install xcodegen`.
3. Get the code. If the current folder isn't already a Zenith checkout (it has project.yml and Packages/IslandCore), run:
   `git clone https://github.com/Redfox-OSS/Zenith-source.git && cd Zenith-source`
4. Read AGENTS.md in the repo before changing anything. It explains the layout, the rules and the gotchas.
5. Generate the Xcode project: `xcodegen generate`.
6. Build Release:
   `xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build`
   It must end with "BUILD SUCCEEDED" and no warnings. (A line saying "failed with exit code 0 but produced no further output" is harmless noise.)
7. Run the tests: `xcodebuild -project Zenith.xcodeproj -scheme Zenith -derivedDataPath build/dd test`. All of them must pass. Show me the summary.
8. Quit any running Zenith (`pkill -x Zenith`), then launch: `open build/dd/Build/Products/Release/Zenith.app`.
9. Tell me what to expect: the island sits in the notch, resting the pointer on the notch opens it, and the capsule icon in the menu bar has Settings. Replacing the volume and brightness pop-ups needs Accessibility, which Zenith asks for when I turn that on. Never click Allow on permission prompts for me.
10. Optional, only if I say yes: set up a stable local signing identity so macOS keeps Zenith's Accessibility permission across rebuilds, following "Stable signing for development" in setup.md.
````

## Option B: by hand

```bash
brew install xcodegen
```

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

Run the tests:

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -derivedDataPath build/dd test
```

For day-to-day work, build `-configuration Debug` instead. Debug builds accept the screenshot and preview flags listed in [AGENTS.md](AGENTS.md#debug-and-screenshot-flags).

## Stable signing for development (optional)

Builds from source are ad-hoc signed. macOS ties the Accessibility permission to the exact signature, so after every rebuild you'd have to turn Zenith off and on again in **System Settings › Privacy & Security › Accessibility**. A self-signed certificate that stays the same fixes that. It's free and stays on your Mac.

1. In **Keychain Access**, choose **Keychain Access › Certificate Assistant › Create a Certificate…**.
   - Name: `Zenith Local Development`
   - Identity Type: **Self Signed Root**
   - Certificate Type: **Code Signing**
2. Find its SHA-1:

   ```bash
   security find-certificate -c "Zenith Local Development" -Z | grep SHA-1
   ```

3. Create `Config/Local.xcconfig`:

   ```
   CODE_SIGN_IDENTITY = Zenith Local Development
   ZENITH_APP_SIGN_FLAGS = --requirements $(SRCROOT)/Config/Local.requirements
   ```

4. Create `Config/Local.requirements`, with your SHA-1 in place of the placeholder:

   ```
   designated => identifier "dev.debz.zenith" and certificate leaf = H"<SHA-1 without spaces>"
   ```

5. Rebuild. The first codesign may ask to use the key in your keychain; choose **Always Allow**.

Both files are git-ignored. Never commit them. `Tools/release/make_dmg.sh` also uses this identity for release builds when there's no Apple Developer ID, so people who install your builds keep their permissions across updates.

## Making a release DMG

```bash
Tools/release/make_dmg.sh
```

This builds Release and lays out the disk image window. It also writes `build/release/Zenith-<version>.dmg` and its SHA-256. With an Apple Developer ID certificate and a stored `notarytool` profile (`zenith-notary`), it also notarizes and staples. See the comments at the top of the script.

## Troubleshooting

| Problem | Fix |
|---|---|
| `xcodegen: command not found` | `brew install xcodegen`, then open a new terminal. |
| `xcode-select: error: tool 'xcodebuild' requires Xcode` | Install Xcode, then run `sudo xcode-select -s /Applications/Xcode.app`. |
| Build fails after pulling | Run `xcodegen generate` again; new files need a regenerated project. |
| Nothing appears at the notch | Make sure only one Zenith is running (`pkill -x Zenith`, then open it again). Zenith also hides while a full-screen app is in front. |
| The volume pop-up is still the macOS one | Turn on **Replace the volume and brightness pop-ups** in Settings › Volume, and give Zenith Accessibility. After an ad-hoc rebuild, turn Zenith off and on in the Accessibility list. |
| Now Playing shows nothing | The helper needs `/usr/bin/perl`, which macOS ships with. Check that a player is actually reporting Now Playing (Music, Spotify, a browser tab). |

Next: [AGENTS.md](AGENTS.md) for how the code is organised, and [design.md](design.md) for the design language.
