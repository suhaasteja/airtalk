# AGENTS.md

Instructions for AI coding agents working on AirTalk: an iOS 26 app that lets two people who speak different languages share one pair of AirPods, each hearing the other translated in their own ear. Everything runs on the iPhone (Apple Speech, Translation and voices); there is no server.

Read [README.md](README.md) for what the app does, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how it works, and [docs/DEVELOPING.md](docs/DEVELOPING.md) for setup details and test findings.

## Setting the app up for a person

Follow these steps in order. Steps marked **(person)** need the human: ask them, wait, then continue.

1. **Check the Mac.**
   - macOS with **Xcode 26** or later (needs the iOS 26 SDK): `xcodebuild -version`.
   - Homebrew and xcodegen: `brew install xcodegen`.
2. **(person) Check the iPhone and AirPods.** iPhone on **iOS 26** (`Settings › General › About`), connected to this Mac by cable or on the same Wi-Fi with Developer Mode on (`Settings › Privacy & Security › Developer Mode`). AirPods paired to the iPhone.
3. **(person) Get a signing team.** In Xcode › Settings › Accounts, sign in with an Apple ID (a free one works) and read the **Team ID** (10 characters).
4. **Create `Signing.local.xcconfig`** at the repo root (it's gitignored) with their team and a bundle ID prefix unique to them:
   ```
   DEVELOPMENT_TEAM = <team ID>
   BUNDLE_ID_PREFIX = com.<theirname>.airtalk
   ```
   The prefix must not be one another team already uses; `com.example.airtalk` (the default) won't sign.
5. **Generate and build:**
   ```sh
   cd AirTalk && xcodegen generate && cd ..
   xcodebuild build -project AirTalk/AirTalk.xcodeproj -scheme AirTalk \
     -destination 'generic/platform=iOS' -derivedDataPath AirTalk/build -allowProvisioningUpdates
   ```
6. **Install on the phone:**
   ```sh
   xcrun devicectl list devices                       # find the iPhone's identifier
   xcrun devicectl device install app --device <identifier> \
     AirTalk/build/Build/Products/Debug-iphoneos/AirTalk.app
   ```
   Alternatively, the person can open `AirTalk/AirTalk.xcodeproj`, choose their iPhone and press Run.
7. **(person) On the iPhone:**
   - With a free Apple ID, trust the developer once: `Settings › General › VPN & Device Management`.
   - Open AirTalk and allow the **Microphone** (the only permission it asks for).
   - Open **⋯ › Languages**, pick the two languages, and tap **Download what's missing** (needs internet once; it can take a few minutes). Tapping Start with models missing opens the same screen.
   - Give one AirPod to the other person, put the phone between them and tap **Start**.
8. **Tell the person:** apps signed with a free Apple ID stop opening after 7 days; reinstall with step 5–6 to renew.

If the build fails with a signing error, the bundle ID prefix is usually the cause (already taken, or the default); pick another prefix and rebuild.

## Development commands

| Task | Command |
|---|---|
| Unit tests (no iPhone needed) | `swift test --package-path Packages/AirTalkCore` |
| Regenerate the Xcode project after editing `project.yml` | `cd AirTalk && xcodegen generate` |
| Build the app | step 5 above |
| Build the research lab app | same, with `AudioLab` in place of `AirTalk` |
| Render test conversations | `python3 tools/render_scenarios.py --run-dir tools/stress_out/run1` (needs `numpy`, `pyyaml`) |
| Language-ID check on the Mac | `tools/local_lid/run.sh` |

The device test tools (`tools/app_local_test.py`, `tools/device_lid_test.py`, `tools/pull_logs.sh`) need `DEVICE=<identifier>` and play audio from the Mac's speakers into the iPhone's mic. Only run them when the person has a phone connected and has agreed.

## Where things live

- `AirTalk/Sources/`: the app (SwiftUI). `LocalEngine` listens, decides who spoke and translates; `Interpreter` coordinates a session; `AudioIO` and `EarRouter` handle the mic and per-ear playback.
- `Packages/AirTalkCore/`: platform-light logic with unit tests: language vote, voice-activity detection, utterance assembly, captions, languages. Put new logic here when it can be tested without a device.
- `AudioLab/`: the research app that proved the audio design; keep it building, but new features go in `AirTalk/`.
- `tools/`: Mac-side test tooling. `docs/history/`: past notes (they describe older code).

## Conventions

- Swift 5 language mode; match the surrounding code's naming and comment style. Keep comments short and about *why*.
- All user-facing text goes in `AirTalk/Sources/Localizable.xcstrings` (English, Brazilian Portuguese, Spanish).
- Run `swift test` and build the app before finishing a change. CI runs the same on every pull request.

## Boundaries: never do these

- **Never route the microphone through the AirPods.** Using the AirPods mic switches Bluetooth to a mode that plays the same mono audio in both ears, which breaks the one-language-per-ear design. Input must stay on the iPhone's built-in mic.
- **Never add network calls, cloud APIs, accounts, analytics or tracking.** On-device and private is the point of the app; propose such changes in an issue first.
- **Never commit** `Signing.local.xcconfig`, `.env`, `docs/apple/`, `tools/stress_out/`, `*/build/`, or anything containing a key, team ID or device identifier.
- Don't hard-code a bundle ID, team ID or device identifier; use `Signing.local.xcconfig` and the `DEVICE` environment variable.
- The `.xcodeproj` folders are generated and gitignored: change `project.yml` and run `xcodegen generate`.
