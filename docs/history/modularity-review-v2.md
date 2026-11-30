# AirTalk: Modularity Review v2

Date: 2026-11-28 · Baseline: `docs/modularity-review.md` (v1, score 4/10) · Code as of `12ff1c2` (refactor steps 0–6 done) · Read-only review (no source changed). `swift test` in `Packages/AirTalkCore`: **24 tests, 5 suites, all pass**.

## 1. Score and verdict

**Overall modularity score: 6.5 / 10** (was 4 / 10)

The refactor did what v1 §7 asked. There is now one `AirTalkCore` package that holds the language vote, the VAD, the buffer helpers, the language model types, the caption store and the Gemini wire format, and it is covered by tests. The CLI and AudioLab call the same `LanguageVote` as the app, so the Stage 0 measurement drift is gone. Local and Cloud sit behind one `TranslationEngine` protocol. `EarRouter` owns the ear mapping. The `isPortuguese`/`landlord`/`pPT` identifiers are gone from the app target, and the known crash and re-entrancy bugs are fixed.

What keeps the score from going higher:
- **`LocalEngine` is still a God object** (lanes, model install, VAD feed, finalize/wait, word window, echo guard, vote, cleanup, translation, TTS). Its per-utterance logic is still in the app target, untested, and still copied in `DualLID`.
- **"Exactly two lanes, lane 0 = host" is now positional instead of named.** The vote is still binary (`pSecond`).
- **The engine protocol leaks concrete I/O.** Engines take `AudioIO` and `EarRouter` and rewire `AudioIO`'s shared callbacks themselves.
- **Every user-visible string from engines is English `String`.**
- **The tests are not wired into CI**, and the CI file itself is stale and untracked.

Steps 7 and 8 are now feasible, but each needs about 3–5 h of groundwork first (§5).

---

## 2. Status of every v1 problem

Legend: ✅ fixed · 🟡 partial · ❌ open. "(lab)" = AudioLab only; v1 had deferred that to step 10.

### 2a. Structure / God objects

| v1 problem | Status | Evidence |
|---|---|---|
| No shared module | ✅ | `Packages/AirTalkCore` (7 files, 24 tests); both `project.yml` depend on it (`AirTalk/project.yml:9-11,23-24`, `AudioLab/project.yml:6-8,20-21`) |
| `Interpreter` God object (14 jobs) | 🟡 | Now 212 lines and about 8 jobs: permission (`Interpreter.swift:71`), lifecycle, route observer (:55-65), event→caption mapping (:110-129), fix actions (:134-168), ear check (:173-186), health log (:191-211), settings (:30-33) |
| `LocalEngine` second God object | ❌ | `LocalEngine.swift:67-221` still does lane setup, model install (:80-83), feed+VAD, finalize/wait (:166-175), word window (:176-180), echo guard (:186-191), vote (:193), cleanup (:195-199), translation and TTS (:210-217) |
| `Side`/`Speaker`/`Line` in the wrong files | ✅ | `Ear` in `AudioBuffers.swift:4`; `Role`/`Language`/`LanguagePair` in `Languages.swift`; `CaptionLine` in `CaptionStore.swift:4` |
| App entry point in `ContentView.swift` | ❌ | `ContentView.swift:4-21` (cosmetic) |
| Local vs Cloud: no common abstraction | ✅ | `Engine.swift:30-36`, `CloudEngine.swift`, `LocalEngine.swift:10` |
| Fix actions silently switch to the local engine in Cloud mode | 🟡 | Now explicit and commented (`Interpreter.swift:131`) and swap is capability-gated (`ContentView.swift:59,66`). Edit & resend still always uses `OnDeviceTranslator` (:160), which fails in Cloud mode when on-device models are missing |
| Zero tests | 🟡 | 24 SwiftPM tests. The app target has no test target, and CI does not run `swift test` (§3 N11) |

### 2b. Duplication (v1 §2 table, row by row)

| Logic | Status | Evidence |
|---|---|---|
| Energy VAD | ✅ | `EnergyVAD.swift`, used by `LocalEngine.swift:46`, `DualLID.swift:64`, `local-lid/main.swift:90` |
| Lane setup / stop | ❌ (lab) | `LocalEngine.swift:67-133` vs `DualLID.swift:72-151` |
| Finalize + 0.4 s wait + word take | ❌ | `LocalEngine.swift:166-180` vs `DualLID.swift:182-200`; CLI `group()` uses **±0.1 s** (`main.swift:112`) vs app **±0.15 s** (`LocalEngine.swift:177`), so drift remains |
| Echo guard | ❌ (lab) | `LocalEngine.swift:186-191,212` vs `DualLID.swift:217-234` |
| Trim punctuation / ≥2 letters | ❌ (lab) | `LocalEngine.swift:195-199` vs `DualLID.swift:223-224` |
| `words(in:)` | 🟡 | `TimedWord.words` (`LanguageVote.swift:18`); the CLI SpeechTranscriber path still has an inline copy at `main.swift:62-68` |
| `meanConfidence`, NL scorer, vote | ✅ | `LanguageVote.swift`; the CLI and lab call it (`main.swift:123-127`, `DualLID.swift:278`). The Interpreter's `pending` copy has been deleted |
| TranslationSession creation | 🟡 | App: `OnDeviceTranslator.swift`. Lab still hard-codes `"en"`/`"pt-BR"` (`DualLID.swift:127-130`) |
| `convert` / RMS dB / pan | 🟡 | App uses `AudioBuffers`; lab still has its own `AudioLab.convert` (`AudioLab.swift:472`, used at `DualLID.swift:158`) and inline dB (`AudioLab.swift:197-201`) |
| `Side` vs `Ear` enums | 🟡 | App: one `Ear`. Lab: `LabEar` with `.both` (`AudioLab.swift:6`) |
| TTS per ear, pin mic, `outputIsHeadphones`, route summary | ❌ (lab) | `AudioIO.swift:90-195` vs `AudioLab.swift:263-296` etc. |
| Restart debounce not ported | ✅ | `AudioIO.swift:37-53` |
| Gemini model / endpoint / setup | 🟡 | App: `GeminiLive.swift:6-36`. Python still has its own copies **and still sends `systemInstruction` by default** (`stress_test.py:30-31,250,255`; docstring :6 still says "same … as the app") |
| Cost constant | 🟡 | `CloudEngine.swift:13`, plus the literal `"≈$4.40/h"` at `ContentView.swift:150`, plus `stress_test.py:34` |
| Device UDID ×3 | ❌ | `pull_logs.sh:5`, `app_local_test.py:17`, `device_lid_test.py:11` |
| Log format as test contract | ❌ | `app_local_test.py:33,40` regex-parses `LocalEngine.swift:215` and `CloudEngine.swift:82`; `device_lid_test.py:14,80` parses `DualLID.swift:208,242` |

### 2c. Hard-coded assumptions (v1 §3)

| v1 item | Status | Evidence |
|---|---|---|
| `Speaker.landlord`, `isPortuguese`, `pPT`, `toPortuguese`, `forLandlord` | ✅ in app, ❌ in lab/CLI | App uses `Role` (`Languages.swift:41`). Lab: `DualLID.swift:15,67-68,214,225`. CLI: `main.swift:104,121` |
| Locale strings in the app | ✅ | All come from `Language` (`Languages.swift:13-21`) |
| Exactly 2 lanes, `lanes[0]` = English | 🟡 | Now "lane 0 = host": `LocalEngine.swift:75,163-164,181,193-200` |
| Binary vote | ❌ | `LanguageVote.swift:34-91` (`first`/`second`/`pSecond`); `LanguagePair.vote` (`Languages.swift:61`) |
| `readyCount == 2` | ❌ (fine for a pair) | `CloudEngine.swift:74` |
| UI copy: PT literals, ear-check phrases | 🟡 | Moved into `UICopy.swift` (EN+PT). Selection by `language.nl == .portuguese` (:23-25). About 20 English literals remain in `ContentView` (§4b) |
| "Show them" English-only | ❌ | `ContentView.swift:220,295` |
| Role↔colour coupling | ❌ | `ContentView.swift:61,67,331` (orange = guest, blue = host); comments "tenant" (:37), "Landlord's half" (:57) |
| Ear default / duplicated flip | ✅ | One `EarRouter.ear(of:)` (`EarRouter.swift:23`). Lab is still fixed EN→R, PT→L (`DualLID.swift:232`) |
| Thresholds as literals / `EngineSettings` | 🟡 | VAD thresholds live in `EnergyVAD.Config`, vote weights in `LanguageVote`. Finalize slack, wait, poll, word window and echo guard are still literals in `LocalEngine.swift:166-212`. There is no `EngineSettings` |

### 2d. Concurrency (v1 §6)

| # | v1 risk | Status | Evidence |
|---|---|---|---|
| 1 | `lanes[0]` after awaits → crash | ✅ | Local copy + identity re-check: `LocalEngine.swift:162,181`; `DualLID.swift:179,201` |
| 2 | Re-entrant `start` | ✅ (caveat) | `starting` guard `LocalEngine.swift:69-71` + 300 ms debounce `AudioIO.swift:41-52`. Caveat N9 |
| 3 | Gemini state unsynchronized | 🟡 | `task`/`ready` behind `Locked` (`GeminiTranslator.swift:24`). `onEvent` is still a plain var, read on socket threads (:17,41,67,84) |
| 4 | `earSnapshot` race | ✅ | `Locked<Ear>` (`EarRouter.swift:11`) |
| 5 | `AudioIO` used off-main; late audio after Stop | 🟡 | Late audio dropped (`CloudEngine.swift:19,60`). Still racy: a route-change restart detaches the players and swaps `engine` on main (`AudioIO.swift:61-62`) while the socket thread calls `play`→`schedule` (:110-127,197-199) |
| 6 | `AudioIO` callbacks unsynchronized | ✅ | `Locked` tuple (`AudioIO.swift:8-13`) |
| 7 | RT-unsafe work in `feed` under lock | ❌ | Sort on every buffer (`EnergyVAD.swift:53`), `removeFirst` (:52), conversions under `feedLock` (`LocalEngine.swift:137-145`). **N lanes multiply this** |
| 8 | `micSink` not under lock | ❌ (lab) | `AudioLab.swift:43,213` |
| 9 | Observer tokens / strong timers | 🟡 | `AudioIO.configObserver` is now kept (:30,38). The Interpreter's route observer token is still discarded (`Interpreter.swift:55`). The `DualLID` timer still captures `self` strongly (:267-270) |
| 10 | Concurrent `utteranceEnded` | ❌ | One `Task` per end (`LocalEngine.swift:154`); both mutate `lane.words` and `ownSpeechUntil` |

### 2e. v1 "5 most valuable tests"

1. Vote fixtures: 🟡 hand-made transcripts in `LanguageVoteTests.swift`; there is no JSON fixture or accuracy floor from `stress_out`.
2. VAD: 🟡 synthetic levels only (`EnergyVADTests.swift`), no WAV fixtures.
3. CaptionStore: ✅ (time injected via `now:`).
4. Gemini parse/setup: ✅ (`CaptionAndGeminiTests.swift:46-65`; no test for a rate-less mime).
5. Session routing with a fake engine: ❌. It is impossible today (N1, and the app target has no test target).

---

## 3. New or remaining problems after the refactor

**N1 · The engine protocol leaks concrete I/O (high).** `start(pair:audio:router:)` takes the concrete `AudioIO` and `EarRouter` (`Engine.swift:34`). Each engine then rewires `AudioIO`'s shared callbacks: Local sets `onMicChunk=nil`, `onMicBuffer` and `onRestart` (`LocalEngine.swift:52-58`) and clears them on stop (:118-119); Cloud sets `onMicBuffer=nil` and `onMicChunk` (`CloudEngine.swift:37-41,50`) but never touches `onRestart`. So engine A's cleanup is what keeps engine B correct. A fake engine, or a file-driven `LocalEngine` for tests, needs a real `AVAudioEngine`. The mic format, mic feed and restart notification should come from the coordinator.

**N2 · Engine vocabulary lives in the app and carries English text.**
- `EngineEvent`/`EngineCapabilities` are in `Engine.swift` (app target). `.status(String)` and `.failed(String)` carry finished English sentences (`LocalEngine.swift:62,64`, `CloudEngine.swift:43,74`), and the errors are `NSError`s with English descriptions (`LocalEngine.swift:60,87`, `CloudEngine.swift:25-26`).
- The event→caption mapping, including the `lineForUtterance` UUID→UUID side table (`Interpreter.swift:43,116-119`), is pure logic that belongs in `CaptionStore`. Simplest fix: let `addUtterance(id:)` reuse the engine's id and drop the table.

**N3 · Duplicate Gemini event enum.** `GeminiTranslator.Event` (`GeminiTranslator.swift:8-14`) copies `GeminiLive.Event` case by case (:80-90). Forward `GeminiLive.Event` instead.

**N4 · Dead code.**
- `EngineCapabilities.streamsAudio` (`Engine.swift:25`, never read)
- `Language.nativeName` and `name` (hard-coded English; `name` is used only in a log at `LocalEngine.swift:219`)
- `LanguagePair.role(speaking:)` (`Languages.swift:57`, unused; it is the API step 7 needs)
- `AudioIO.outputIsStereoBluetooth` (:105)
- the `instruction:` parameter, always `nil` (`CloudEngine.swift:31-32`, `GeminiTranslator.swift:21,26`)
- `typealias Line` (`Interpreter.swift:5`)

**N5 · Duplicated state.**
- `hostEar` lives in `Interpreter.swift:31` and `EarRouter.swift:11`, synced by `didSet`, with both defaults hard-coded to `.left`.
- `endSilence` lives in three places (`Interpreter.swift:32`, `LocalEngine.swift:24`, `vad.config`).
- Each engine keeps a private `pair` defaulting to `.englishPortuguese` (`LocalEngine.swift:18`, `CloudEngine.swift:17`). That is harmless today but a trap once the pair is user-chosen.

**N6 · Three different TTS-duration heuristics.**
- `0.4 + chars/13` for the "playing" cue (`EarRouter.swift:35`)
- `0.6 + chars/13` for the ear check (`Interpreter.swift:183`)
- `0.5 + 0.075·chars` for the echo guard (`LocalEngine.swift:212`)

Characters per second varies a lot by language (CJK, Thai), so all three break in step 7. `AudioIO.speak` already sees the synth's end marker (`AudioIO.swift:159-160`). Expose an `onFinished` callback and drive the cue, the ear check and the echo guard from real playback.

**N7 · `LocalEngine` per-utterance logic is untestable and still duplicated.** The finalize predicate, the word window, the cleanup, the minimum-letters rule, the echo guard and vote→role are about 40 lines of pure logic (`LocalEngine.swift:166-200`). They depend only on `[TimedWord]`, times and the pair, yet they sit in a `@MainActor` class next to `SpeechAnalyzer`. Copies exist in `DualLID.swift:182-234` and, drifted, in `main.swift:108-118`. **Step 7 rewrites exactly this code.**

**N8 · Fix actions bypass the engine.**
- `retranslate` always calls `OnDeviceTranslator` (`Interpreter.swift:160`).
- `swapLanguage` assumes the other language is `speaker.other` (:137). That is only true for 2 lanes.
- `CaptionLine.alternate` is a single `String` (`CaptionStore.swift:9`) with no language attached.

**N9 · Silent no-op start.** If a restart is in flight, `startLanes` returns early (`LocalEngine.swift:69`). `start()` then still reports "Listening" (:64), and a restart that arrives mid-start is dropped, so the lanes keep the old mic format.

**N10 · Speech after Stop.** After `await translator.translate` (`LocalEngine.swift:210`) nothing re-checks `running` before `router.speak` (:213), so a translation can play after Stop. Together with N/v1#10 (concurrent ends), slower N-lane decisions make overlap more likely.

**N11 · CI.**
- `.github/` is **untracked** (`git status`: `?? .github/`).
- Its matrix and secrets step still name `LiveTranslate` (`ci.yml` build job), which no longer exists after the rename.
- There is no `swift test` job. The 24 tests protect nothing until it runs (macOS, no simulator, about 1 min).

**N12 · `local-lid` is still EN/PT-shaped.**
- `Utterance.en`/`.pt` (`main.swift:104`), `group(en:pt:)` (:108), hard-coded `en_US`/`pt_BR` (:153-154), `"pt"`/`"en"` labels (:128-130).
- It cannot score a new pair, so step 7 has no offline accuracy check.

**N13 · Swift 5 mode hides isolation bugs.** Package and app both use Swift 5 (`Package.swift:13,15`; `SWIFT_VERSION: "5.0"`).
- `EarRouter.play` is `nonisolated` but touches the non-Sendable `AudioIO` (`EarRouter.swift:44-46`).
- `LocalEngine.feed` touches main-actor `self.onEvent` from `DispatchQueue.main.async` closures (:150-154).

These compile today and would be errors in Swift 6. Not urgent, but don't add more of them.

**N14 · Minor.**
- `Interpreter.Mode.rawValue` is both the UI label and the log text (`Interpreter.swift:13,83`; `ContentView.swift:115`). `LayoutMode` does the same (`ContentView.swift:24`).
- `Health` is fine, but the session-summary math in `Interpreter.swift:200-211` belongs next to it.

---

## 4. Readiness for steps 7 and 8

### 4a. Step 7: N lanes, any on-device language pair, downloads, N-way vote, picker

**Readiness: 4/10.** The types exist, but the lane logic, the vote and the model handling all assume two fixed, pre-installed languages.

| Blocker | Where | Change |
|---|---|---|
| Binary vote | `LanguageVote.swift:34-91`, `Languages.swift:61` | N-way API below; keep the 2-way wrapper and test equivalence |
| Positional 2 lanes, lane↔role | `LocalEngine.swift:26-38,75,163-200` | Lanes keyed by `Language`; role from `pair.role(speaking:)` |
| Per-utterance logic in the app | `LocalEngine.swift:166-200` | Move to Core as `UtteranceAssembler` (pre-fix P3) |
| `Language` only from 2 presets; not Codable; English names | `Languages.swift:5-38` | `init?(bcp47:)`, Codable, names from `Locale` |
| Pair not persisted; engines keep stale defaults | `Interpreter.swift:30`, `LocalEngine.swift:18`, `CloudEngine.swift:17` | `@AppStorage`-backed pair; engines get it only via `start` |
| Silent speech-model download inside `start` | `LocalEngine.swift:80-83` (status stays "Getting ready…") | `LanguageAssets` service, run before Start, with progress |
| Translation cannot download | `OnDeviceTranslator.swift:28` uses `TranslationSession(installedSource:target:)`; `warmUp` swallows errors (:20-21) | Downloads need the UI-hosted `.translationTask` flow; check `LanguageAvailability` first |
| Missing voice fails silently | `AudioIO.swift:146-149` returns with no signal | Return `Bool` / report via `LanguageAssets.voices` |
| Single `alternate` string; swap = `speaker.other` | `CaptionStore.swift:9`, `Interpreter.swift:137` | `alternates: [Alternate]` with language |
| One conversion per lane under lock | `LocalEngine.swift:139-143` | Convert once per distinct format (lanes usually share 16 kHz) |
| CLI is EN/PT only | `main.swift:104-154` | Drive from `LanguagePair` + `UtteranceAssembler` |
| Picker UI | `ContentView.swift:113-139` (menu) | Language section, disabled while running; shows readiness |

**Proposed API (Core unless noted):**

```swift
// Languages.swift
public struct Language: Hashable, Codable, Sendable, Identifiable {
    public let id: String                                  // BCP-47 "pt-BR"
    public init?(bcp47: String)                            // nl = NLLanguage(languageCode); nil if NL lacks it
    public var nl: NLLanguage { get }
    public var geminiCode: String { get }                  // languageCode, overridable table for zh-Hant etc.
    public func displayName(in locale: Locale) -> String   // locale.localizedString(forIdentifier: id)
    public var locale: Locale { get }
}
public struct LanguagePair: Hashable, Codable, Sendable {
    public var host: Language, guest: Language
    public var lanes: [Language] { get }                   // distinct; [host, guest] today, room for N
    public func role(speaking: Language) -> Role?
    public var isValid: Bool { get }                       // host.nl != guest.nl (vote can't split same-NL pairs)
    public var vote: LanguageVote { LanguageVote(candidates: lanes.map(\.nl)) }
}

// LanguageVote.swift
public struct LanguageVote: Sendable {
    public init(candidates: [NLLanguage])
    public struct Result: Sendable, Equatable {
        public let probabilities: [NLLanguage: Double]     // sums to 1
        public var winner: NLLanguage? { get }
        public let confidenceVote, textVote, coverageVote: [NLLanguage: Double]?
    }
    /// Confidence: softmax(gain 12) over lane means (= today's sigmoid for N=2).
    /// Text: NLLanguageRecognizer constrained to candidates, on every transcript, averaged.
    /// Coverage: each lane's share of letters. Tie band 0.05 → text winner.
    public func decide(_ transcripts: [NLLanguage: [TimedWord]]) -> Result
    @available(*, deprecated) public func decide(first: [TimedWord], second: [TimedWord]) -> TwoWayResult
}

// UtteranceAssembler.swift (new: replaces LocalEngine:166-200, DualLID:182-234, main.swift:108-118)
public struct LaneBuffer: Sendable { public var words: [TimedWord] = []; public var finalizedThrough = 0.0
    public mutating func take(start: Double, end: Double, slack: Double) -> [TimedWord] }
public struct Alternate: Hashable, Sendable { public let language: Language; public let text: String }
public struct UtteranceDecision: Sendable, Equatable {
    public let language: Language, speaker: Role, text: String
    public let alternates: [Alternate]                     // by descending probability
    public let vote: LanguageVote.Result
}
public struct UtteranceSettings: Sendable { finalizeSlack = 0.15, finalizeWait = 0.4, lagTolerance = 0.2,
                                            wordSlack = 0.15, minLetters = 2 }
public enum UtteranceAssembler {
    public static func isCaughtUp(_ lanes: [LaneBuffer], end: Double, s: UtteranceSettings) -> Bool
    public static func decide(_ words: [Language: [TimedWord]], pair: LanguagePair,
                              s: UtteranceSettings) -> UtteranceDecision?
}
public struct EchoGuard: Sendable {                        // driven by real playback end (N6)
    public mutating func playbackEnded(at: Date)
    public mutating func playbackStarted(estimatedEnd: Date)
    public func shouldIgnore(speechStartedAt: Date, earbuds: Bool) -> Bool
}

// App: LanguageAssets.swift
enum AssetState: Sendable { case installed, downloadable, unsupported }
struct PairReadiness { var speech: [Language: AssetState]; var translation: [Role: AssetState]; var voice: [Language: Bool]
                       var isReady: Bool { get } }
@MainActor protocol LanguageAssets {
    func supportedLanguages() async -> [Language]   // SpeechTranscriber.supportedLocales ∩ LanguageAvailability ∩ voices
    func readiness(of pair: LanguagePair) async -> PairReadiness
    func installSpeech(for pair: LanguagePair) -> AsyncThrowingStream<Double, Error>  // AssetInventory request.progress
}
// Translation downloads: a view modifier around `.translationTask(config) { try await $0.prepareTranslation() }`
// run per direction before Start; OnDeviceTranslator keeps installedSource sessions for the hot path.
```

Engine changes: `EngineEvent.utterance(id:, speaker:, language:, text:, alternates: [Alternate])`. `LocalEngine.startLanes` iterates `pair.lanes`. Lanes become `[Language: Lane]`. `utteranceEnded` = finalize all → `isCaughtUp` poll → `take` → `UtteranceAssembler.decide` → `EchoGuard` → translate. Serialize the ends through one `AsyncStream` (v1#10). Also check AssetInventory's reserved-locale limit (`AssetInventory.maximumReservedLocales` / `reserve(locale:)`) when users switch between many languages, and verify this on device.

### 4b. Step 8: String Catalog, per-participant rendering, ear-check per language, no landlord coupling

**Readiness: 5/10.** `CaptionPane` already takes a per-viewer `copy` (`ContentView.swift:58,65,200`), which is the right seam. Most strings bypass it, though, and engine strings can't be localized at all.

| Blocker | Where | Change |
|---|---|---|
| `UICopy` table, EN/PT only, picked by `nl == .portuguese` | `UICopy.swift:5-54` | Replace with `Localizable.xcstrings` + `ParticipantCopy` |
| English literals outside `UICopy` | `ContentView.swift:71-82` (clear/edit dialogs), 100, 114-136 (menu), 144, 150, 185, 220 & 295 ("Show them"), 271 (a11y hint) | Catalog keys; host-language ones under the host's locale |
| Enum raw values as labels | `Interpreter.swift:13`, `ContentView.swift:24` | `var title: LocalizedStringResource` |
| Engine/Interpreter status as English `String` | `Interpreter.swift:72,102,165,176`; `LocalEngine.swift:60,62,64,87`; `CloudEngine.swift:26,43,74` | Typed `EngineStatus` / `EngineFailure` (pre-fix P2); view localizes |
| Spoken ear-check needs a `String` in the **listener's** language, not the app locale | `Interpreter.swift:179`, `UICopy.swift:38-39,52-53` | Bundle lookup per language (below); duration from real playback (N6) |
| Pane locale and RTL | `ContentView.swift:58-67` | `.environment(\.locale)` + `\.layoutDirection` from `Locale.Language(...).characterDirection` (Arabic/Hebrew guest pane) |
| `ShowThemCard` only gets `closeText` | `ContentView.swift:85,310-334` | Apply the guest locale modifier to the whole card |
| Role colours / landlord wording | `ContentView.swift:37,57,61,67,331` | `Role.tint` in one place; neutral comments |
| No catalog entry for most "any" languages | n/a | Fallback chain: exact → language code → English; guest phrases may be machine-translated once via `OnDeviceTranslator` (host→guest session already exists) and cached |

**Proposed API:**

```swift
// Core (pure, testable): which .lproj to use for a participant.
public enum Localization {
    /// Wraps Bundle.preferredLocalizations(from:forPreferences:) → e.g. "pt-BR" → "pt-BR" | "pt" | "en".
    public static func best(for language: Language, available: [String], fallback: String = "en") -> String
}
// Core: replaces .status(String) / .failed(String)
public enum EngineStatus: Sendable, Equatable {
    case preparing, downloading(Language, progress: Double), connecting(ready: Int, of: Int)
    case listening(turnTaking: Bool), checkingEars, stopped
}
public enum EngineFailure: Error, Sendable, Equatable {
    case micPermissionDenied, micNotRunning, noAudioFormat(Language), noAPIKey
    case translationUnavailable(from: Language, to: Language), server(String)   // server text shown verbatim
}

// App
struct ParticipantCopy {
    let language: Language
    private let bundle: Bundle                      // Bundle.main's .lproj chosen by Localization.best
    init(_ language: Language, in main: Bundle = .main)
    func callAsFunction(_ key: String.LocalizationValue) -> String   // String(localized: key, bundle: bundle)
    func earCheck(for role: Role) -> String
}
extension View { func participant(_ language: Language) -> some View }  // locale + layoutDirection
extension Role { var tint: Color { get } }
```

Rendering note: SwiftUI `Text`/`Label` with `LocalizedStringKey` resolve against the environment locale (the usual preview trick), so `.participant(pair.guest)` on the rotated pane may be enough for view strings. Verify on a device with a non-matching system language. `String(localized:)` ignores the environment (its `locale:` parameter only formats), so anything spoken or put in a `String` must go through `ParticipantCopy`'s explicit bundle.

---

## 5. Modularity fixes before steps 7–8

Only fixes that clearly pay off for 7/8. **M** = cheap must-do.

| # | Fix | Effort | Why now |
|---|---|---|---|
| P1 **M** | Commit `.github/`, rename `LiveTranslate`→`AirTalk` in `ci.yml`, add a `swift test --package-path Packages/AirTalkCore` job on push | 0.5 h | Steps 7–8 change the vote and the copy; the tests must actually gate (N11) |
| P2 **M** | Move `EngineEvent`/`EngineCapabilities` to Core; `.status`/`.failed` → `EngineStatus`/`EngineFailure`; `addUtterance(id:)` and drop `lineForUtterance`; one `CaptionStore.apply(_ event:)` with tests | 1.5 h | Step 8 can't localize free-form English; makes event→caption testable (N2) |
| P3 **M** | Extract `UtteranceAssembler` + `LaneBuffer` + `EchoGuard` + `UtteranceSettings` into Core, **already keyed by `Language`**; `LocalEngine` uses it; tests for take/caught-up/cleanup/min-letters/echo | 2.5 h | Step 7 is mostly this code; doing it first makes step 7 a data change (N7) |
| P4 **M** | N-way `LanguageVote.decide([NLLanguage: [TimedWord]])` + 2-way wrapper + an equivalence test over all current fixtures, plus a 3-language fixture | 2 h | Pure and test-first; derisks the riskiest part of step 7 |
| P5 **M** | `Language`: `init?(bcp47:)`, Codable, Locale-derived names; `LanguagePair.lanes`/`isValid`; delete the engines' default `pair` | 1 h | Picker and persistence need it; removes the N5 trap |
| P6 **M** | Serialize `utteranceEnded` via one `AsyncStream`; re-check `running` before `speak`; make the `startLanes` early return throw or queue a restart | 0.5 h | N lanes slow decisions, so overlap bugs get more frequent (N9, N10, v1#10) |
| P7 **M** | Dead-code sweep: `streamsAudio`, `nativeName`/`name`, `outputIsStereoBluetooth`, `instruction:`, `GeminiTranslator.Event`, `typealias Line` | 0.5 h | Less surface to generalize (N3, N4) |
| P8 | `AudioIO.speak(..., onFinished:)`; drive the "playing" cue, the ear check and the echo guard from real playback; delete the 3 heuristics | 1 h | Character-rate heuristics are wrong for many languages (N6) |
| P9 | Engine I/O seam: the coordinator owns `AudioIO` callbacks and calls `engine.feed(_:)`/`engine.micFormatChanged(_:)`; output via an `AudioOutput` protocol that `EarRouter` implements | 2 h | Lets `LocalEngine` be driven from WAV files in `local-lid`, giving N-lane offline accuracy for any pair (N1, N12) |
| P10 | Port `local-lid` onto `UtteranceAssembler` + `LanguagePair` (args `--host en-US --guest es-ES`) | 1 h (after P3) | The only way to measure a new pair before device testing |

Must-dos P1–P7 take about **8.5 h**; with P8–P10 the total is about **12.5 h**. Do P3, P4 and P10 in that order: they turn "any language pair" from a device experiment into something measured offline.

**Can wait (no payoff for 7/8):**
- AudioLab/`DualLID` onto Core (v1 step 10; the lab duplication is tolerable)
- `tools/config.json` for UDID/model/cost and the stale `USE_SYSINSTR=True`, plus JSON log events instead of regex (v1 step 11)
- the RT-safe VAD percentile (v1 step 12; revisit if N≥3 lanes shows glitches)
- `AVAudioSession`/`Clock` seams and an app test target
- the restart-vs-socket `schedule` race (v1#5; rare, Cloud only)
- the Interpreter route-observer token
- moving `@main` out of `ContentView`
- Swift 6 language mode
- moving the session-summary math into `Health`
