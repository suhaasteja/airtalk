# AirTalk

> One AirPod each, one conversation.

<p align="center"><img src="docs/media/airtalk-demo.svg" alt="Animated illustration: an English speaker talks with a Portuguese-speaking landlord, an Italian cook and a Japanese delegate; each person hears the other in their own language, in their own AirPod" width="100%"></p>

## Why

I rent from a landlord who speaks Brazilian Portuguese; I speak English. Translation apps made us pass a phone back and forth and wait for it to talk, which turns a quick chat about a leaking sink into a slow, awkward exchange. Apple's own Live Translation needs both people to wear their own AirPods, and dedicated translation earbuds are one more gadget to buy and carry.

AirTalk uses what's already in my pocket: I hand over one AirPod, and we just talk. Each of us hears the other in our own language, in our own ear, about a second after they finish a sentence.

## What it is

AirTalk is an iPhone app for in-person conversations between two people who speak different languages (default: English and Brazilian Portuguese, pt-BR). Each person wears one AirPod from a shared pair. The iPhone's built-in microphone hears both people. Each person hears a spoken translation of the other person in their own ear, and the screen shows captions for both sides. Everything runs on the iPhone: no account, no API key, no network needed once the language models are downloaded.

## How it works

```
                 ┌──────────────────────────────── iPhone ─────────────────────────────────┐
  both voices    │                                                                         │
 ──────────────▶ │  built-in mic ──┬──▶ SpeechTranscriber (en-US) ──┐                      │
                 │  (.playAndRecord,├──▶ SpeechTranscriber (pt-BR) ──┤                      │
                 │   A2DP only,    └──▶ EnergyVAD (end of utterance)│                      │
                 │   no HFP)                                        ▼                      │
                 │                     LanguageVote: who spoke, in which language          │
                 │                                   │                                     │
                 │                     Apple Translation (TranslationSession)              │
                 │                                   │                                     │
                 │                     AVSpeechSynthesizer ──▶ pan −1 / +1 (listener's ear)│
                 │                                   │   captions (both languages, flipped) │
                 └───────────────────────────────────┼─────────────────────────────────────┘
                                                     ▼  Bluetooth A2DP (stereo, output-only)
                         LEFT AirPod: host   │   RIGHT AirPod: guest   (configurable)
```

- **Input** is always the iPhone mic. When the AirPods mic (HFP) is active, iOS sends mono audio, which ruins the per-ear split.
- **Recognition**: one on-device `SpeechTranscriber` per language runs on the same mic audio. An energy VAD ends each utterance after a short pause (0.6 s by default); then every transcriber is finalized.
- **Language ID**: SpeechTranscriber doesn't detect the language, so `LanguageVote` (in `Packages/AirTalkCore`) compares what each language's recognizer heard and picks the speaker and language. On the EN/pt-BR stress clips it got 35 of 36 utterances right (AudioLab T11). **Hold-to-talk** buttons, one per person, skip the vote.
- **Translation**: Apple's on-device Translation framework, after a one-time model download.
- **Output**: the translation is spoken with an on-device `AVSpeechSynthesizer` voice and hard-panned into the listener's ear only, over stereo A2DP. Without earbuds an echo guard ignores what the mic hears while the phone speaks.

## Repository layout

| Path | What it is |
|---|---|
| `AirTalk/` | The app (SwiftUI; code name AirTalk). `project.yml` → xcodegen → `AirTalk.xcodeproj` |
| `Packages/AirTalkCore/` | Shared, tested logic: language vote, VAD, utterance assembly, captions, languages. Also the `local-lid` Mac tool |
| `AudioLab/` | Research lab app used to prove the design on a real iPhone (tests T1–T11: routing, per-ear split, on-device STT/translation/TTS, language ID). Its findings are below |
| `tools/render_scenarios.py` | Renders synthetic test conversations (`say` + mixing, reverb, noise) to `tools/stress_out/<run>/<scenario>/input.wav` + `truth.json` (gitignored) |
| `tools/app_local_test.py`, `tools/device_lid_test.py` | Play those clips from the Mac into the iPhone mic and summarise what AirTalk / AudioLab did |
| `tools/local_lid/run.sh` | Runs the on-device language-ID pipeline on the Mac over the same clips |
| `docs/history/` | Design notes, reviews and test reports written along the way (they describe the code as it was then) |
| `TASKS.md` | Phased task list and test log |

## Hardware tested

- iPhone 15 Pro (iPhone16,1), iOS 26.2
- AirPods Pro 2 (USB-C, A3047), paired to the iPhone
- Recommended iPhone settings for testing: Mono Audio off, Automatic Ear Detection off, Spatial Audio / Head Tracking off, Conversation Awareness off

## Setup

Requirements: macOS with **Xcode 26.6** (iOS 26 SDK) and an Apple ID signed in to Xcode. No API key is needed.

```sh
brew install xcodegen
cd AirTalk && xcodegen generate # regenerate the project after any project.yml change
open AirTalk.xcodeproj
```

For signing, create `Signing.local.xcconfig` at the repo root (gitignored) containing `DEVELOPMENT_TEAM = <your team ID>`, or pick a team in Xcode. Then select your iPhone and press Run. Developer Mode must be enabled on the phone. On first Start the app asks to download the speech and translation models for the chosen languages. AudioLab builds the same way from `AudioLab/`.

Test clips for the Mac-to-iPhone tools: `python3 tools/render_scenarios.py --run-dir tools/stress_out/run1` (needs `numpy` and `pyyaml`). The device tools need `DEVICE=<identifier>` from `xcrun devicectl list devices`.

## Test lab findings (AudioLab, 2026-11-28)

- ✅ **Per-ear stereo split works**, both on its own and while recording (`.playAndRecord` + `.allowBluetoothA2DP`, with HFP off and the preferred input set to the built-in mic).
- ❌ **The AirPods mic (HFP) sends the same mono audio to both ears.** Use the iPhone mic.
- ✅ Leak from the earbuds into the iPhone mic is negligible (≤ +6 dB).
- ✅ The mic keeps running with the screen locked (tested for 30 s, background audio mode).
- ✅ On-device SpeechTranscriber works for en-US and pt-BR, but it **does not detect the language**: the pt-BR model happily transcribes English. Final results arrive about 2–3 s after speech. Running one transcriber per language and voting (T11) solves this.
- ✅ On-device Translation EN↔pt-BR takes 54–470 ms, after a one-time preparation of about 25 s.
- ✅ AVSpeechSynthesizer voices Samantha (en-US) and Luciana (pt-BR) play correctly in one ear each.

## Status

- **Now**: on-device only. Two people, one AirPod each, face-to-face captions, any supported language pair, ear-assignment setting, ear check, fix-a-mistake menu, hold-to-talk.
- **History**: v0.1 used two Gemini Live translate sessions (a "Cloud" mode, with an API key embedded in the build and a cost meter). It was removed on 2026-11-29; the research and stress-test notes are in [`docs/history/`](docs/history/).
- **Next**: a real conversation test, better voices (Enhanced/Premium). See [`TASKS.md`](TASKS.md).

## License

None yet (all rights reserved). Files under `docs/apple/` are excerpts of Apple documentation, © Apple Inc., kept for personal reference.

## License

[MIT](LICENSE)
