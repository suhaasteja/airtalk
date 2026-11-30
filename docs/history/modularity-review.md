# AirTalk — Modularity Review

Date: 2026-11-28 · Scope: `LiveTranslate/Sources`, `AudioLab/Sources`, `tools/` · Read-only review (no code changed).

**Overall modularity score: 4 / 10**

What works: the files are small and each has a name that matches what it does. `AudioIO`, `GeminiTranslator`, `PhonePose` and `Log` are cohesive and have no UI dependencies. The audio-thread / main-actor split is deliberate and commented, and the Gemini wire protocol sits in one class.

What holds the score down:
- There is no shared module. The core algorithm (VAD + dual-transcriber language vote) exists in 3 copies, 4 for the NL scorer, and the copies have **already drifted**: the Mac CLI uses an unweighted vote, so Stage 0 no longer measures what ships.
- `Interpreter` is a God object with about 14 responsibilities.
- Local and Cloud are not behind a common abstraction. They use two unrelated event styles and two caption-grouping algorithms.
- The language pair is baked into *types and identifiers*, not just strings (`isPortuguese: Bool`, `toPortuguese`, `pPT`, `Speaker.landlord`, `lanes[0]` = English).
- There are zero tests, and no test target in either `project.yml`.

---

## 1. Module map

All app code compiles into one target per app, so there are no access-control boundaries: a "module" is a file. CI (`.github/workflows/ci.yml`) only builds and runs no tests.

### LiveTranslate

| File | Responsibility | Imports | Types it references |
|---|---|---|---|
| `ContentView.swift` (331) | `@main` app entry and `-autoStart` hook (L3-18), layout mode, controls menu, `Waveform`, `CaptionPane`, `CardActions`, `ShowThemCard`. All UI copy (EN + hard-coded PT). | SwiftUI | `Interpreter`, `Interpreter.Mode`, `Line`, `Speaker`, `PhonePose`, `UIPasteboard`, `Interpreter.dollarsPerSessionMinute` |
| `Interpreter.swift` (360) | Defines `Speaker`, `Line`; the session controller (see God object below). | AVFoundation, Foundation, NaturalLanguage | `AudioIO`, `Side`, `LocalEngine`, `LocalEngine.Utterance`, `GeminiTranslator`, `GeminiTranslator.Event`, `Log`, `AVAudioSession`, `AVAudioApplication`, `NLLanguageRecognizer`, `Bundle.main` |
| `LocalEngine.swift` (302) | On-device pipeline: 2 `SpeechAnalyzer` lanes, energy VAD, finalize/wait, word windowing, echo guard, language vote, `TranslationSession` ×2. | AVFoundation, NaturalLanguage, Speech, Translation | `AudioIO.convert` (static), `Log` |
| `GeminiTranslator.swift` (117) | One Gemini Live WebSocket session: setup JSON, audio send, message parsing to an `Event` enum. | Foundation | `Log` |
| `AudioIO.swift` (219) | Defines `Side`. AVAudioSession/engine lifecycle, mic tap, dB level, 16 kHz PCM chunking, per-ear PCM playback, per-ear TTS, chime, route queries, `convert` helper. | AVFoundation | `Log`, `AVAudioSession`, `NotificationCenter` |
| `PhonePose.swift` (23) | Flat/held detection with hysteresis. | CoreMotion, SwiftUI | none |
| `Log.swift` (50) | os.Logger plus a rolling file in Documents. | Foundation, os | none |

### AudioLab

| File | Responsibility | References |
|---|---|---|
| `AudioLabApp.swift` | entry | `ContentView` |
| `AudioLab.swift` (486) | Defines `Ear` (L6) and `SessionMode`. Session modes T1–T10, route observer/restart, mic tap, tones, TTS per ear, record/playback, echo test, single-locale transcription, `convert`/`toMono48k`. | AVFoundation, Speech, UIKit |
| `DualLID.swift` (359) | T11: the prototype of `LocalEngine`, plus a UI-facing `LIDUtterance`, health timer, and "Stage 2" translate+speak. | `AudioLab.convert` (static), `Ear` |
| `ContentView.swift` (256) | Test-lab UI. Wires `DualLID.speak`/`log`/`micSink` to `AudioLab` (L28, L109-121). | `AudioLab`, `DualLID` |

### tools

- `local_lid/main.swift` (231): a standalone Mac CLI compiled with `swiftc` by `run.sh`, so it cannot import app code. It runs a file-mode transcribe ×2, offline VAD, a grouper and the vote, and scores the vote against `truth.json`.
- `stress_test.py`, `gemini_smoke.py`: Python Gemini clients. Each has its own copy of `MODEL`, `URL` and the setup message.
- `app_local_test.py`, `device_lid_test.py`: launch the app and **parse its log lines with regexes**, so the log format is a de-facto API.
- `pull_logs.sh`, `make_secrets.sh`: support scripts. A device UDID is hard-coded in three places.

### Dependency diagram (LiveTranslate)

```
                  LiveTranslateApp / ContentView ──────────► PhonePose
                         │  (EnvironmentObject; reads Line, Speaker,
                         │   Interpreter.Mode, Interpreter.dollarsPerSessionMinute)
                         ▼
                    Interpreter  (Speaker, Line)  ───────────────► Log
            ┌────────────┼───────────────────────┐
            ▼            ▼                       ▼
      LocalEngine    GeminiTranslator ×2      AudioIO (Side)
            │  static AudioIO.convert ───────────►│
            │                                     │
            └─ closures: speak / outputIsHeadphones / onUtterance …
                 call back into Interpreter ─► AudioIO        ◄─ onRestart ─┐
                                                              AudioIO ─────┘ ─► Interpreter ─► LocalEngine.start
   NaturalLanguage used directly by Interpreter AND LocalEngine
   AVAudioSession used directly by Interpreter (notification) AND AudioIO
```

```
AudioLab:  ContentView ─► AudioLab (Ear) ◄── static convert ── DualLID
                           ▲ micSink / onEngineRestart / speak closures wired in ContentView
tools/local_lid: standalone (copy-paste of the vote), no edges
```

**Cycles.** There are no compile-time type cycles. There are two **runtime callback loops**:
- `AudioIO.onRestart` → `Interpreter` → `LocalEngine.start`.
- `LocalEngine.speak` / `outputIsHeadphones` → `Interpreter.play` → `AudioIO.speak`. The engine reaches back up through closures to query and drive output.

**Layering smells:**
- `Side`, a domain concept, lives in `AudioIO.swift`.
- `LocalEngine` depends on `AudioIO` only for a static helper.
- The app entry point lives in `ContentView.swift`.
- `Speaker`/`Line` (the domain model) live in `Interpreter.swift`.

### God objects

**`Interpreter` — yes.** It is 360 lines with 14 `@Published` properties, and it owns:
1. Mic permission (L74-77)
2. Mode switching and lifecycle (L73-82, L271-284)
3. Local wiring through 6 callbacks (L86-133)
4. Cloud wiring: two sessions, `readyCount`, language-prefix filtering (L232-269, L294-328)
5. API key loading from `Bundle` (L233-237)
6. The caption model with **two different grouping algorithms**: ID-based for Local (L91-104), time-based `lineGap` for Cloud (L330-359)
7. A live "pending" language guess with its own NL copy (L215-228)
8. Ear routing and the `playingTo` timer heuristic (L136-150, L300)
9. Fixes: swap and resend through `retranslate` (L155-186)
10. Ear check (L190-205)
11. Replay (L208-212)
12. Route-change observation and mic pinning (L59-71)
13. Settings: `endSilence`, `myEar`, `earCheckAtStart`
14. The cost constant (L47)

Two consequences:
- The fixes always go through `LocalEngine.translate` and on-device TTS, **even in Cloud mode** (L178, L180). For a cloud line, "Edit & resend" silently switches engines.
- `LocalEngine` is a second, smaller God object: VAD, ASR lanes, LID, echo guard and translation in one class. `AudioLab` is acceptable for a test lab.

---

## 2. Duplication

| Logic | LiveTranslate | AudioLab | tools | Notes |
|---|---|---|---|---|
| Energy VAD (percentile floor, +9 dB, 7 s cap, 0.25 s min) | `LocalEngine.swift` 159-191 | `DualLID.swift` 173-205 | `local_lid/main.swift` 80-108 (offline variant: 20 ms frames, **20th pct, +8 dB**, minGap 0.3) | The CLI's VAD differs from the device VAD. |
| Lane setup (transcriber, asset install, format, analyzer, results task) | `LocalEngine.swift` 69-106 | `DualLID.swift` 88-130 | `local_lid/main.swift` 23-55 (file mode) | |
| Lane stop | `LocalEngine.swift` 138-148 | `DualLID.swift` 148-156 | — | |
| Finalize, 0.4 s wait, take words ±0.15 s | `LocalEngine.swift` 194-213 | `DualLID.swift` 208-231 | `group()` 127-137 (±0.1 s) | |
| Echo guard (`ownSpeechUntil`, 0.5 + 0.075 s/char) | `LocalEngine.swift` 215-220, 239 | `DualLID.swift` 244-249, 262 | — | |
| Trim punctuation, ≥2 letters | `LocalEngine.swift` 224-228 | `DualLID.swift` 251-252 | — | |
| `words(in: AttributedString)` | `LocalEngine.swift` 252-260 | `DualLID.swift` 305-313 | `main.swift` 37-43 | |
| `meanConfidence` (char-weighted) | `LocalEngine.swift` 262-266 | `DualLID.swift` 315-319 | `main.swift` 139-143 **and** inline in `segment()` 64-67 | 4 copies |
| NL en/pt probability | `LocalEngine.swift` 268-276; **`Interpreter.swift` 217-224** (returns 0.5 instead of nil) | `DualLID.swift` 321-329 | `main.swift` 111-119; `stress_test.py` 463-468 (stop-word variant) | 4 Swift copies |
| Language vote | `LocalEngine.swift` 278-301 (weights 1/2/1 + tie-break) | `DualLID.swift` 331-358 (same, plus vote tags) | `main.swift` 147-169: **unweighted mean, no tie-break**. Drifted. | The Stage 0 accuracy numbers do not describe the shipped vote. |
| TranslationSession en↔pt-BR creation | `LocalEngine.swift` 108-111, 128-133 (twice in one file) | `DualLID.swift` 138-141 | — | |
| `convert(buffer, with:, to:)` | `AudioIO.swift` 206-218 | `AudioLab.swift` 472-485 | — | identical |
| RMS → dB | `AudioIO.swift` 123-130 | `AudioLab.swift` 197-201 | `main.swift` 87-91 | |
| Mono → hard-panned stereo | `AudioIO.swift` 194-204 (`Side`) | `AudioLab.swift` 309-323 (`Ear` incl. `.both`) | — | Two enums for the same idea: `Side` (AudioIO:3) and `Ear` (AudioLab:6). |
| TTS per ear (one synth per utterance, one converter, end marker) | `AudioIO.swift` 142-169 (best-quality voice) | `AudioLab.swift` 263-296 (default voice, hops to main per chunk) | — | |
| Pin built-in mic | `AudioIO.swift` 82-87 | `AudioLab.swift` 141-148 | — | |
| `outputIsHeadphones` | `AudioIO.swift` 188-192 | `AudioLab.swift` 218-222 | — | identical |
| Engine-config-change restart | `AudioIO.swift` 35-46 (no debounce, no re-entrancy guard) | `AudioLab.swift` 67-83 (300 ms debounce + `restartPending`) | — | The lab's version is safer and was not ported. |
| Route summary | `AudioIO.swift` 89-95 | `AudioLab.swift` 150-160 | — | |
| Gemini model, endpoint, setup message | `GeminiTranslator.swift` 18-20, 41-50 | — | `gemini_smoke.py` 15-16, 56-62; `stress_test.py` 30-31, 254-262 | `stress_test.py` still sends a `systemInstruction` (`USE_SYSINSTR = True`, L250; docstring L6 says "same as the app"), but the app dropped it (Interpreter L239). Drifted. |
| Cost per session-minute | `Interpreter.swift` 47; `ContentView.swift` 146 ("≈$4.40/h" literal) | — | `stress_test.py` 34 | |
| Device UDID | — | — | `pull_logs.sh` 5, `app_local_test.py` 15, `device_lid_test.py` 18 | |
| Log-line format as test contract | `LocalEngine.swift` 232-233, 242-243 | `DualLID.swift` 236-237 + `ContentView.swift` 28 (`"T11 "` prefix) | regexes `app_local_test.py` 31, `device_lid_test.py` 14 | Rewording a log string breaks the tools silently. |

### How to dedupe: local Swift package `AirTalkCore`

```
Packages/AirTalkCore/
  Package.swift            // platforms: iOS 26, macOS 26
  Sources/AirTalkCore/     // pure, Foundation + NaturalLanguage only
     Language.swift        // Language, LanguagePair, Participant, Role, Side
     LanguageVote.swift    // Word, meanConfidence, textScore, vote(...)
     EnergyVAD.swift       // value type, `mutating func process(db:duration:) -> VADEvent?`
     WordWindow.swift      // take words in [start,end]±slack
     CaptionStore.swift    // Line, grouping (ID-based + streaming), injected Clock
     GeminiProtocol.swift  // setup-message builder + message parser (pure JSON)
     EngineSettings.swift
  Sources/AirTalkAudio/    // AVFoundation helpers
     BufferTools.swift     // convert, rmsDB, panToStereo, toMono48k
     EarPlayer.swift       // players + per-ear TTS + chime (shared by both apps)
     RouteWatcher.swift    // pin mic, headphones?, summary, debounced restart (AudioLab's version)
  Sources/AirTalkSpeech/   // Speech + Translation
     TranscriberLane.swift // lane setup/stop, words(in:) from AttributedString
     LocalPipeline.swift   // VAD + lanes + vote + echo guard (what LocalEngine and DualLID share)
  Sources/local-lid/       // executable target replacing tools/local_lid/main.swift + run.sh
  Tests/AirTalkCoreTests/  // fixtures: words JSON, WAVs from tools/stress_out/run1
```

- Both `project.yml` files get a `packages: AirTalkCore: { path: ../Packages/AirTalkCore }` entry, and each target gets a dependency on the products it uses (xcodegen supports local packages).
- `DualLID` becomes a thin `ObservableObject` over `LocalPipeline` that adds lab telemetry (vote tags, timing, health).
- The CLI becomes `swift run local-lid …`, which uses **the same** `LanguageVote` as the app.
- The Python tools cannot share Swift code. Move `MODEL`, `URL`, cost and the UDID into one `tools/config.json` (or `.env`) that both the Python scripts and `make_secrets.sh` read.

---

## 3. Hard-coded assumptions blocking extension

### Language pair (blocks the "any language pair" issue)

- **Types and identifiers:**
  - `Speaker { me, landlord }` (Interpreter:5)
  - `pending: (text, portuguese: Bool)` (Interpreter:34)
  - `landlordEar` (:42)
  - `toPortuguese`/`toEnglish` (:51-52)
  - `play(…, forLandlord:)` (:136)
  - `Utterance.isPortuguese`, `pPT` (LocalEngine:14, 18)
  - `toPortuguese_`/`toEnglish` (:52-53)
  - `translate(_:toPortuguese:)` (:126)
  - `speak` closure `isForLandlord` (:28)
  - `portugueseProbability` (:278)
- **Structural:**
  - Exactly 2 lanes, with `lanes[0]` assumed English (LocalEngine:195, 212).
  - The vote is binary P(pt).
  - `readyCount == 2` (Interpreter:312).
- **Locale strings:**
  - `"en_US"`, `"pt_BR"` (LocalEngine:71)
  - `"en"`/`"pt-BR"` TranslationSession (LocalEngine:108-111, 129, 132)
  - Voices `"en-US"`/`"pt-BR"` (LocalEngine:240; Interpreter:180, 197-198, 211)
  - Gemini targets `"pt"`/`"en"` and `sourcePrefix` (Interpreter:240-246)
  - NL constraints `[.english, .portuguese]` (LocalEngine:271, Interpreter:219)
  - Warm-up `"Olá"` (LocalEngine:115)
  - The error hint names English & Portuguese (LocalEngine:246)
- **UI copy:**
  - Portuguese literals in ContentView: L220 "Tocando a tradução…", L243-247 welcome text, L278-295 menu labels, L321 "Toque para fechar"
  - Ear-check phrases (Interpreter:197-198)
  - "Show them" is English-only (L214, L292)
  - The English welcome text says "their Portuguese" (L247)
  - Roles are tied to colors (orange/blue, L57, L63, L327)
- **Copies outside the app:** AudioLab and the tools hard-code the same pair (DualLID throughout; `stress_test.py` 39-42 `INSTR`, `EAR`, `TARGETS`).

### Ear mapping

- The default is `myEar = .left` (Interpreter:41).
- The ear math is duplicated: `landlordEar` (:42) and the inline flip in the Cloud audio path (:300).
- In AudioLab the mapping is fixed: EN→RIGHT, PT→LEFT (DualLID:260).

### Model, network and audio formats

- **Gemini:** model `gemini-3.5-live-translate-preview` and the endpoint (GeminiTranslator:18-20); the input MIME `rate=16000` (:63); a default output rate of 24 kHz (:112).
- **Audio formats:** 48 kHz stereo/mono, 16 kHz PCM16, 100 ms chunks, tap buffer of 1024 (AudioIO:18-21, 64).

### Thresholds and magic numbers

| Value | Where | Meaning |
|---|---|---|
| 0.6 s | LocalEngine:33, 65; Interpreter:40; ContentView:126 picker [0.5…1.2] | end-of-utterance silence |
| 7.0 s | LocalEngine:35 | forced cut |
| +9 dB, 10th pct, 8 s window, −60 dB initial floor, ≥10 samples | LocalEngine:119, 163-168 | VAD |
| 0.25 s | LocalEngine:180 | min speech |
| +0.15 s finalize, 0.4 s wait, −0.2 s target, 30 ms poll, ±0.15 s word window | LocalEngine:197-209 | finalize |
| 0.5 + 0.075 s/char | LocalEngine:239 | echo guard |
| ≥2 letters | LocalEngine:226 | min utterance |
| sigmoid gain 12, 0.2/0.8 one-sided, ≥3 chars NL, ≥6 letters coverage, weights 1/2/1, tie band 0.05 → 0.56/0.44 | LocalEngine:278-301 | vote |
| 2.5 s `lineGap` | Interpreter:48 | Cloud caption grouping |
| 0.4 + chars/13 s; 450 ms; 0.6 + chars/13 | Interpreter:144, 200, 202 | playing-cue and ear-check timing |
| 0.037 $/min | Interpreter:47 (+ ContentView:146 literal) | cost |
| 0.6 / 0.85, 0.3 s | PhonePose:12-18 | pose hysteresis |
| −60 / 45 dB | ContentView:168 | waveform scaling |

### Proposed config and type design

```swift
public struct Language: Hashable, Codable, Sendable {
    public let id: String                       // BCP-47, e.g. "pt-BR"
    public var speechLocale: Locale             // SpeechTranscriber ("pt_BR")
    public var translation: Locale.Language     // TranslationSession
    public var nl: NLLanguage                   // NLLanguageRecognizer constraint
    public var voice: String                    // AVSpeechSynthesisVoice language
    public var geminiCode: String               // "pt"
    public var warmUpPhrase: String             // "Olá"
}

public enum Role: String, Codable, Sendable { case host, guest }   // replaces Speaker.me/.landlord
public enum Side: String, Codable, Sendable { case left, right }   // one enum for both apps (+ `both` only in lab)

public struct Participant: Identifiable, Codable, Sendable {
    public let id: Role
    public var displayName: String              // "You", "Landlord"
    public var language: Language
    public var ear: Side
}

public struct LanguagePair: Codable, Sendable {
    public var host: Participant
    public var guest: Participant
    public func other(_ r: Role) -> Participant
    public func participant(speaking lang: Language) -> Participant?
    public mutating func swapEars()
    public static let enUS_ptBR: LanguagePair     // today's behaviour as a preset
}

public struct VADSettings: Codable, Sendable {
    var thresholdDB = 9.0, floorPercentile = 0.10, floorWindow = 8.0, initialFloorDB = -60.0
    var endSilence = 0.6, maxUtterance = 7.0, minSpeech = 0.25
}
public struct LIDSettings: Codable, Sendable {
    var weights = (confidence: 1.0, text: 2.0, coverage: 1.0)   // as a struct for Codable
    var sigmoidGain = 12.0, tieBand = 0.05, minTextChars = 3, minCoverageLetters = 6
    var finalizeSlack = 0.15, finalizeWait = 0.4, wordWindowSlack = 0.15
}
public struct CloudSettings: Codable, Sendable {
    var model = "models/gemini-3.5-live-translate-preview"
    var endpoint: URL, inputRate = 16_000, defaultOutputRate = 24_000.0
    var dollarsPerSessionMinute = 0.037, systemInstruction: String? = nil
}
public struct EngineSettings: Codable, Sendable {
    var vad = VADSettings(), lid = LIDSettings(), cloud = CloudSettings()
    var captionLineGap = 2.5, ttsCharsPerSecond = 13.0, echoGuardPerChar = 0.075
}
```

- **N-way vote.** Generalize `portugueseProbability` to `LanguageVote.score(_ transcripts: [Language: [Word]]) -> [Language: Double]`:
  - The confidence vote becomes a softmax over the per-lane mean confidence (gain 12).
  - The text vote uses `NLLanguageRecognizer` constrained to the pair, applied to each transcript and averaged.
  - The coverage vote uses each lane's share of letters.
  - With 2 languages it reduces exactly to today's formula. Keep a regression test that asserts this.
- **UI copy.** Move it to a String Catalog. Render each pane in its participant's locale (`String(localized:…, locale:)` or `.environment(\.locale, participant.language.locale)`; verify on device that lookup follows the environment). Store ear-check phrases as localized strings keyed per language.

---

## 4. Engine abstraction

**Today the two engines share no abstraction.**
- **Local:** six ad-hoc closures (`onLive`, `onSpeaking`, `onUtterance`, `onTranslation`, `speak`, `outputIsHeadphones`), discrete utterances with IDs, and TTS requested *from* the engine.
- **Cloud:** two raw `GeminiTranslator`s with an `Event` enum. `Interpreter` filters them by language prefix, counts ready events, groups streamed deltas by time, and plays PCM from the socket thread.

They also need different mic input: an `AVAudioPCMBuffer` + dB for Local versus 16 kHz PCM16 chunks for Cloud, which is why `AudioIO` has three callbacks.

### Proposed protocol

```swift
public enum EngineEvent: Sendable {
    case state(EngineState)                         // .preparing(String) / .ready / .stopped(reason?)
    case speaking(Bool)                             // VAD (Local) — Cloud may never emit
    case live(Role, String)                         // volatile text, optional
    case utterance(SegmentID, Role, text: String, alternate: String?)     // Local: one shot
    case transcriptDelta(Role, String)              // Cloud: streaming input transcription
    case translation(SegmentID?, Role, String, isFinal: Bool)            // Local: SegmentID + final; Cloud: nil + deltas
    case audio(to: Role, OutputAudio)               // who should HEAR it
    case error(EngineError)
}

public enum OutputAudio: Sendable {
    case pcm16(Data, sampleRate: Double)            // Gemini streaming audio
    case speech(String, Language)                   // Local: render with on-device TTS
}

public struct EngineCapabilities: OptionSet { static let retranslate, languageSwap, vadEvents, billedPerMinute }

public enum MicFeed { case nativeBuffers; case pcm16k(chunk: TimeInterval) }

public protocol TranslationEngine: AnyObject {
    var capabilities: EngineCapabilities { get }
    var micFeed: MicFeed { get }
    var events: AsyncStream<EngineEvent> { get }
    func start(pair: LanguagePair, settings: EngineSettings, micFormat: AVAudioFormat) async throws
    nonisolated func feed(_ frame: MicFrame)        // audio thread; MicFrame = buffer+dB or pcm16 Data
    func translate(_ text: String, from: Language, to: Language) async throws -> String   // fixes
    func stop()
}
```

How each engine fits:
- **LocalEngine** emits `.utterance` and then `.translation(id, …, isFinal: true)` followed by `.audio(to: listener, .speech(text, lang))`. It no longer calls back up for TTS. The echo guard needs "is output headphones?" and "when did our speech end?", which come in through a small injected `OutputMonitor` protocol and not through a closure into Interpreter.
- **CloudEngine** is a new adapter that owns the two `GeminiTranslator`s. Inside it sit `readyCount`, the `sourcePrefix` filter and the pair→target mapping. It emits `.transcriptDelta` / `.translation(nil, …, isFinal: false)` and `.audio(to:, .pcm16)`.
- **Audio delivery.** Low-latency PCM must not hop to the main actor. Expose audio through a separate nonisolated sink (`var audioSink: (@Sendable (Role, OutputAudio) -> Void)?`) that a thread-safe `EarRouter` handles; text events stay on the `AsyncStream`.
- **`EarRouter`** maps Role → Side from a lock-protected `LanguagePair` snapshot. It plays `.pcm16` through `AudioIO.play` and `.speech` through TTS, and owns the `playingTo` cue.
- **`CaptionStore`** turns both event styles into `Line`s. It does ID upserts for Local and time-gap grouping (today's `appendOriginal`/`appendTranslation`) for Cloud.
- **Fixes** call `engine.translate` and are gated by `capabilities`. Cloud can implement it with a one-off Gemini text call, or report the capability as missing and have the UI hide the action. Either way it is explicit, which fixes today's silent switch to the local engine.
- **`Interpreter`** shrinks to a `SessionCoordinator`: choose an engine, wire `AudioIO` to `engine.feed`, forward events to `CaptionStore`/`EarRouter`, and expose state to the UI.

---

## 5. Testability

**Unit-testable today, after small visibility changes.** No test target exists yet.
- `LocalEngine` `meanConfidence`, `textPortuguese`, `portugueseProbability` (static, but `private`, L262-301)
- `DualLID.decide` (static, internal: the easiest entry point today)
- `AudioIO.convert` / `AudioLab.convert` (static; runs on the simulator or a Mac)
- `PhonePose` hysteresis, if the gravity handling is extracted

**Blocked:**
- **Singletons and globals:**
  - `AVAudioSession.sharedInstance()` (AudioIO:47, 78, 83, 90, 98, 189)
  - `NotificationCenter.default` (Interpreter:60, AudioIO:36)
  - `Bundle.main` API key (Interpreter:233)
  - `AVAudioApplication.requestRecordPermission` (Interpreter:74)
  - `Log` writes to Documents on every call
- **Time:**
  - `Date()` inline in caption grouping (Interpreter:95, 103, 331, 343), the decision path (LocalEngine:196, 203, 216, 239) and the echo guard
  - `Task.sleep` for timing (Interpreter:146, 200, 202; LocalEngine:205)
- **Concrete framework types with no seam:** `SpeechTranscriber`, `AssetInventory`, `TranslationSession`, `AVSpeechSynthesizer`, `URLSessionWebSocketTask` (GeminiTranslator:24, 37), `CMMotionManager`.
- **VAD is unreachable:** it lives inside `LocalEngine.feed`, which returns early when `feeds` is empty (L153), so it can't run without live analyzers.
- **Caption grouping is private** and works on `@Published lines` inside a `@MainActor` class that builds an `AudioIO` and `LocalEngine` in its initializer.
- **Gemini parsing is private** (`handle`, L92) and tied to the socket.

### The 5 most valuable tests to add

1. **Language-vote fixtures and a parity check.** Record per-word `(text, start, end, confidence)` for both lanes from the device or the CLI on the `tools/stress_out/run1` scenarios. Commit them as JSON next to `truth.json` and assert ≥ the current accuracy. Add a 2-language equivalence test for the future N-way vote. This catches the drift that already exists between the CLI and the app.
2. **`EnergyVAD` on WAV fixtures.** Feed `input.wav` in 1024-frame buffers and assert: region count and on/off within ±0.3 s of `truth.json`; the 7 s forced cut; the 0.25 s minimum; and floor adaptation for `s07a_pink_snr15` / `s07b_babble_snr5`.
3. **`CaptionStore` grouping with an injected clock.**
   - Cloud: same-speaker deltas within 2.5 s merge; a translation arriving after a pause attaches to the next line by the same speaker; a translation with no original creates a line.
   - Local: an ID upsert; `clear()` resets indexes.
4. **Gemini message parser and setup builder.** Cover `setupComplete`; `inputTranscription.languageCode`; `modelTurn.inlineData` with `audio/pcm;rate=24000` and with no rate; `goAway`; a close reason. Snapshot the setup JSON (target, `echoTargetLanguage: false`, no `systemInstruction`).
5. **Session routing with a `FakeTranslationEngine`.**
   - Role → ear, including after `swapEars()` mid-session (today's `earSnapshot` path).
   - Retranslate direction after "Wrong language".
   - The regression from §6: an utterance that ends while `stop()` runs does not crash.

Prerequisites: add a test target (a SwiftPM `Tests/` in `AirTalkCore` is simplest, because `swift test` runs on macOS CI without a simulator), plus `Clock` / `AudioSessionProviding` protocols at the seams above.

---

## 6. Concurrency and thread-safety risks

Ordered by severity:

1. **Likely crash: `LocalEngine.swift:195-212`, and the same in `DualLID.swift:209-230`.** `guard lanes.count == 2` runs before two `await`s (finalize L201, poll loop L204-206). If the user taps Stop, or a route change calls `start()`→`stop()` during those awaits, `lanes = []` (L146) and `take(lanes[0])` at L212 traps with index out of range. Fix: capture `let lanes = self.lanes` before the awaits, or re-check after them.
2. **Re-entrant `LocalEngine.start`: `Interpreter.swift:112-115` with `AudioIO.swift:35-46`.** Every `AVAudioEngineConfigurationChange` restarts the engine synchronously (no debounce) and spawns `Task { local.start }`. `start()` awaits model and format work (L75-85), so two overlapping starts interleave on the main actor. The first set of lanes is overwritten without `stop()`, which leaks analyzers that are still fed. `DualLID` has a `starting` guard (L84-86) and `AudioLab` a 300 ms debounce with `restartPending` (L71-81). Neither was ported.
3. **`GeminiTranslator` has no synchronization.**
   - `task` is written on the main thread (L38, L70).
   - It is read on the audio thread in `sendAudio` (L61) and on the URLSession delegate queue (L74, L79-80).
   - `isReady` is written on the delegate queue (L95) and read on the audio thread (L61).
   - `onEvent` is read from several threads.
   - Fix: put the state behind an `OSAllocatedUnfairLock`, or make the class an actor and keep `sendAudio` nonisolated behind a lock.
4. **`Interpreter.swift:44` `nonisolated(unsafe) var earSnapshot`.** It is written by the `myEar` `didSet` on main (L41) and read on the socket thread (L299). This is a formal data race; it is benign in practice for a one-byte enum, but the pattern will not survive richer state such as a `LanguagePair`. Use a lock or `Atomic`.
5. **`Interpreter.swift:50` `nonisolated private let audio = AudioIO()`.** `AudioIO` is a non-Sendable class with mutable state, used from main and from the socket thread (`audio.play`, L301). During a route-change restart, `start()` detaches and re-attaches the player nodes and swaps `engine` (AudioIO:53-58) on main while `play` → `schedule` → `players[side].scheduleBuffer` runs on the socket thread. Scheduling on a detached node can throw an Objective-C exception. Late Gemini audio after `stop()` is also still scheduled, because there is no `running` check at L297-302.
6. **`AudioIO` callback properties are unsynchronized.** `onMicChunk`, `onMicBuffer` and `onLevel` (L9-12) are reassigned on main (Interpreter:108-111, 248-256) and read on the audio thread (AudioIO:129-136). `pending` (L24) is mutated on the audio thread (L134-137) and reset on main (L63). Today it is mostly safe because the tap is removed first, but nothing enforces that.
7. **`LocalEngine.feed` does real-time-unsafe work while holding `feedLock` (L152-183).**
   - It runs two `AVAudioConverter` conversions and a `recentDB.sorted()` of about 375 floats with allocation on every buffer, all on the real-time audio thread.
   - `start()`/`stop()`/`endSilence.didSet` take the same lock on main (L33, L117, L139), so the main thread can stall behind the audio thread.
   - Fix: keep a running percentile (a ring buffer plus a small histogram) and convert outside the lock.
8. **`AudioLab.swift:43` `nonisolated(unsafe) var micSink`.** It is not under `tapLock`. It is read on the audio thread (L213) and written on main (ContentView:61, 117; AudioLab:76-78).
9. **`MainActor.assumeIsolated` in observers** (Interpreter:63; AudioLab:60, 70, 88, 234; DualLID:296). These are correct only because `queue: .main` / a main-run-loop `Timer` is used, which keeps them correct but brittle. Observer tokens are discarded and never removed (Interpreter:60, AudioLab:55-91). `DualLID.swift:298` captures `self` strongly in a repeating timer, which leaks until `stop()`.
10. **Back-to-back `utteranceEnded` calls run concurrently** (LocalEngine:189 spawns a Task per end). They interleave at awaits, both mutate `lane.words` (L209), and both write `ownSpeechUntil` (L239). There is no data race (main actor), but word attribution and ordering can go wrong. Serialize them through an `AsyncStream` of end events.
11. **Low risk:**
    - `Log.swift:16` `nonisolated(unsafe) handle` is confined to a serial queue, which is fine.
    - The shared `DateFormatter` (L17, L28) is used from any thread. It is thread-safe on modern OSes but worth noting.

---

## 7. Prioritized refactor plan

Each step leaves both apps building and working. Estimates assume one developer familiar with the code.

### Before adding more features

| # | Step | Effort | Unlocks |
|---|---|---|---|
| 0 | **Hotfixes.** Re-check `lanes` after the awaits in `utteranceEnded` (LocalEngine + DualLID). Add a `starting` guard to `LocalEngine.start`. Port AudioLab's debounce and `restartPending` to `AudioIO`'s config observer. Drop Gemini audio when not running. | 1 h | Removes the crash and analyzer-leak risks (§6 #1, #2, #5) |
| 1 | **Create `Packages/AirTalkCore` with a test target.** Move `Word`, `meanConfidence`, the NL scorer and the vote (exact current weighted version) into it. Reference it from both `project.yml`s. Replace `tools/local_lid` with a `local-lid` executable target. Delete the 3 private copies. Add `swift test` to CI (cheap: no simulator needed). | 3 h | One vote everywhere; fixes the CLI drift; test #1 |
| 2 | **Extract `EnergyVAD`** as a value type (no locks inside; `LocalEngine` keeps the lock), plus `BufferTools` (`convert`, `rmsDB`, `panToStereo`). Unify `Side`/`Ear`. | 2 h | Test #2; tune VAD offline on WAVs |
| 3 | **Thread-safety pass:** a lock or actor for `GeminiTranslator` state, the `earSnapshot` lock, a lock for the `AudioIO` callbacks, and the `micSink` fix. | 2 h | Safe base for the engine split |
| 4 | **Introduce `Language` / `Participant` / `LanguagePair` / `EngineSettings`** with the single preset `.enUS_ptBR`. Replace literals and rename `isPortuguese`→`language`, `forLandlord`→`listener: Role`, `Speaker`→`Role`. No behaviour change. | 4 h | The language-pair issue becomes a data change; thresholds become tunable |
| 5 | **Extract `CaptionStore`** (`Line`, both grouping modes, injected `Clock`) and `GeminiProtocol` (setup builder + parser). | 3 h | Tests #3 and #4; Interpreter loses about 120 lines |
| 6 | **`TranslationEngine` protocol** plus a `CloudEngine` adapter (two sessions, ready count, prefix filter) and `LocalEngine` conformance (events instead of 6 closures; `OutputAudio.speech` instead of calling `speak`). Add an `EarRouter` (ear mapping, PCM/TTS, `playingTo`). `Interpreter` becomes a thin coordinator. Capabilities gate the fix actions. | 6 h | Test #5; new engines (e.g. hybrid: local ASR + cloud MT) plug in without touching the UI |

### Can wait (after the above, alongside features)

| # | Step | Effort | Unlocks |
|---|---|---|---|
| 7 | **Generalize `LocalEngine` to N lanes** from the `LanguagePair`: no `lanes[0]` = English, N-way vote, with the 2-language regression test. Add a language picker to the UI. | 4 h | Ships "any language pair" for Local |
| 8 | **Move UI copy to a String Catalog**, rendered per participant locale; ear-check phrases per language; drop the role colors' coupling to the "landlord". | 3 h | Localized guest pane for any pair |
| 9 | **Seams:** `AudioSessionProviding` and `RouteWatcher` protocols (shared by both apps), a `Clock`, and `SpeechLane`/`Translator` protocols over Speech and Translation. | 4 h | Interpreter- and engine-level tests without a device |
| 10 | **Port `DualLID` and `AudioLab` onto the `AirTalkAudio`/`AirTalkSpeech` products**: the lab becomes a telemetry wrapper over `LocalPipeline`. | 3 h | The lab tests exactly the shipping pipeline |
| 11 | **Tooling config:** `tools/config.json` for model, endpoint, cost and device UDID (env override) shared by the Python scripts. Replace log-regex parsing with a structured JSON log line (`Log.event("utterance", [...])`). | 2 h | No silent breakage when log wording changes; no drift in the Python Gemini setup |
| 12 | **Performance:** a running-percentile VAD floor and converting outside `feedLock` on the audio thread. | 2 h | Lower real-time-thread jitter |

Steps 0–6 take about 21 h and turn the codebase from "prototype that works" into one where the language-pair issue, new engines and regression tests are mechanical. Do steps 0 and 1 first in any case: they are cheap and remove a crash and a measurement drift that already exist.
