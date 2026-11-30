# AirTalk build log (originally "AirPods Live Translate")

> Kept for history; current plans are in [ROADMAP.md](../../ROADMAP.md).

Goal: iPhone app that translates EN ↔ pt-BR live, fully on-device. One AirPod each; iPhone mic listens;
captions on screen; translated speech panned to the listener's ear.

## Phase 0 — Setup
- [x] Install Xcode from the Mac App Store (Xcode 26.6, iOS 26.5 SDK)
- [x] Xcode selected, license accepted, first-launch components installed, iOS 26.4 simulator present
- [x] Sign in to Xcode with an Apple ID
- [x] Connect iPhone to Mac via USB, tap "Trust" (paired ✓)
- [x] Enable Developer Mode; Xcode signed in; AudioLab installed & trusted
- [x] Pair AirPods with the **iPhone** (Bluetooth) — not the Mac
- [ ] Record device info: iPhone 15 Pro (iPhone16,1), iOS 26.2 ✓ — AirPods Pro 2 USB-C (A3047) ✓ — firmware: TBD
- [ ] iPhone settings: Mono Audio OFF, Automatic Ear Detection OFF, Spatial Audio/Head Tracking OFF, Conversation Awareness OFF

## Phase 1 — Device test lab (SwiftUI app, "AudioLab")
- [x] T1 ✅ PASS (2026-11-28) Stereo split: play tone/voice in LEFT only, then RIGHT only — confirm with one bud in each ear
- [x] T2 ✅ PASS (2026-11-28) Split while recording: same as T1 with iPhone built-in mic active (`.playAndRecord` + `.allowBluetoothA2DP`, no HFP, preferred input = built-in mic)
- [x] T3 ✅ IN = iPhone Microphone (watch for OUT=Receiver if AirPods drop). Route check: show current input/output route on screen; confirm input is built-in mic, output is AirPods A2DP
- [x] T4 ❌ AirPods mic (HFP) → same audio in both ears. Confirmed: must use iPhone mic
- [x] T5 ✅ 20 s recording at 48 kHz, played per ear. Mic capture quality: record both speakers ~1 m apart, play back, show level meter
- [x] T6 ✅ leak ≤ +6 dB (negligible). Echo/leak: does earbud playback show up in the iPhone mic?
- [x] T7 ✅ en-US + pt-BR supported & installed; 'Olá tudo bem' + English transcribed correctly. On-device speech: SpeechTranscriber available for en-US and pt-BR? partial-result latency
- [x] T8 ✅ EN→PT first call 25 s (one-time model prep), then 54–167 ms. On-device translation: TranslationSession EN↔pt-BR, languages downloaded, latency
- [x] T9 ✅ Samantha (en-US) + Luciana (pt-BR) compact voices work per ear. TTS voices: list pt-BR / en-US AVSpeechSynthesizer voices, play sample per ear
- [x] T10 ✅ mic kept running 30 s with screen locked. Screen lock / background: does audio + mic keep running with screen locked?

## Phase 1 findings
- AirPods must be output-only (A2DP); iPhone mic for input.
- On-device SpeechTranscriber does NOT detect language: pt-BR model happily transcribes English. Solved on-device: one transcriber per language + LanguageVote (T11), plus hold-to-talk buttons.
- On-device finals arrive ~2–3 s after speech; translation 50–470 ms after first-run prep (25 s).

## Phase 2 — Translation engine spike
- [x] (History) Cloud spike: v0.1 ran 2 Gemini Live translate sessions (→pt, →en), one per ear, with a cost meter. Smoke test: translated speech ~3.7 s after the speaker starts. Stress-tested in docs/history/stress-test-results.md.
- [x] Fully on-device pipeline (T7→T8→T9, T11 language vote) built as the Local engine
- [x] **2026-11-29: Cloud (Gemini) mode removed.** The app is on-device only; no API key, ephemeral tokens or cost meter. Gemini notes kept in docs/history/.
- [ ] Real-device test of the on-device app (latency, caption grouping, audio quality)

## Known issues (fix later)
- [x] TTS repeated itself (multiple end-markers from AVSpeechSynthesizer.write) — fixed: stream chunks, ignore empty buffers
- [x] TTS crackly (new AVAudioConverter per chunk) — fixed: one converter per utterance
- [x] Two buttons in one List row both fired (EN+PT transcribe at once) — fixed: .borderless
- [x] pt-BR TTS 'no audio' (empty first resampler chunk) — fixed: skip empty chunks
- [ ] Voice clarity: download Enhanced/Premium Samantha + Luciana voices

## Phase 3 — MVP app
- [x] Live captions UI (both languages, large text, the other person's half flipped to face them)
- [x] Ear assignment setting (who wears Left vs Right)
- [x] Echo guard: without earbuds, utterances heard while the phone speaks are ignored
- [x] Turn-taking fallback: hold-to-talk button per person
- [ ] Real conversation test with my landlord (the conversation that inspired the app); note failures

## Phase 4 — Polish (later)
- [ ] Keep running with screen locked
- [ ] Conversation history / transcript export
