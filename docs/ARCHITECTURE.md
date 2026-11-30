# Architecture

How AirTalk turns two people talking into two translated audio streams, one per ear. Everything below runs on the iPhone; there is no server. For setup see [AGENTS.md](../AGENTS.md); for test findings see [DEVELOPING.md](DEVELOPING.md).

## The big picture

```mermaid
flowchart LR
    mic["iPhone built-in mic<br/>(hears both people)"] --> audio[AudioIO]
    audio -->|mic buffers| engine[LocalEngine]
    engine -->|one stream per language| sa["SpeechAnalyzer +<br/>SpeechTranscriber<br/>(en-US, pt-BR, …)"]
    sa -->|timed words| engine
    engine -->|who spoke? which language?| core["AirTalkCore<br/>EnergyVAD · LanguageVote ·<br/>UtteranceAssembler"]
    engine -->|text| tr["OnDeviceTranslator<br/>(Apple Translation)"]
    tr -->|translation| engine
    engine -->|events| interp[Interpreter]
    interp -->|captions, status| ui[SwiftUI screens]
    engine -->|speak to listener| router[EarRouter]
    router --> audio
    audio -->|"voice, panned hard left or right"| pods["AirPods (stereo)<br/>left ear: one person<br/>right ear: the other"]
```

Three decisions shape everything else:

1. **The microphone is always the iPhone's.** If iOS uses the AirPods' mic, Bluetooth switches to a call mode that sends the same mono audio to both earbuds, and the per-ear split is lost. AirTalk sets the audio session to play-and-record with stereo Bluetooth output only, and pins input to the built-in mic after every route change (`AudioIO.pinBuiltInMic`).
2. **Apple's speech recognizer doesn't detect languages, so AirTalk runs one per language.** Each language in the pair gets its own `SpeechTranscriber` on the same audio. When someone stops talking, a vote over the transcripts decides which language was spoken, and therefore who spoke.
3. **Everything is on-device.** Speech (`SpeechAnalyzer`), translation (`Translation`) and voices (`AVSpeechSynthesizer`) are Apple frameworks with local models.

## Code map

```mermaid
flowchart TB
    subgraph app["AirTalk app (AirTalk/Sources)"]
        direction TB
        views["ContentView · CaptionPane · TalkButton · ShowThemCard<br/>LanguageSetupView · PhonePose"]
        interp2["Interpreter<br/>session, captions, settings, fix actions, ear check"]
        engine2["LocalEngine<br/>(TranslationEngine protocol)"]
        services["AudioIO · EarRouter · OnDeviceTranslator<br/>LanguageAssets · ParticipantCopy · Log · Health"]
        views --> interp2 --> engine2 --> services
        interp2 --> services
    end
    subgraph core["Packages/AirTalkCore (unit-tested, no UI)"]
        direction TB
        c1["Languages: Language, Role, LanguagePair"]
        c2["EnergyVAD · LanguageVote · Utterance<br/>(LaneBuffer, UtteranceAssembler, EchoGuard)"]
        c3["CaptionStore · EngineEvents · AudioBuffers · Localization"]
    end
    app --> core
    lab["AudioLab (research app)"] --> core
    cli["local-lid (Mac command-line tool)"] --> core
```

| Piece | File(s) | Job |
|---|---|---|
| **Interpreter** | `AirTalk/Sources/Interpreter.swift` | The coordinator, on the main thread. Starts and stops a session, turns engine events into caption lines and status, remembers settings (language pair, push-to-talk, ear side), and runs the fix actions: *wrong language*, *edit & resend*, *play again*. Also the ear check and the battery/heat log. |
| **LocalEngine** | `AirTalk/Sources/LocalEngine.swift` | The pipeline: feeds the mic to every language's recognizer, ends utterances, decides the language, translates, and asks EarRouter to speak. Reports to Interpreter through `EngineEvent`s only; it never touches the UI. |
| **AudioIO** | `AirTalk/Sources/AudioIO.swift` | `AVAudioEngine` with a mic tap and two player nodes, one per ear, mixed to stereo. Speech is synthesized to buffers (`AVSpeechSynthesizer.write`), converted to mono, then panned fully to one channel. Restarts the engine after route changes. |
| **EarRouter** | `AirTalk/Sources/EarRouter.swift` | Maps a person to an ear (host left by default, swappable) and reports who is currently hearing something, for the "Playing to them…" cue. |
| **OnDeviceTranslator** | `AirTalk/Sources/OnDeviceTranslator.swift` | One cached `TranslationSession` per direction, warmed up at start so the first real sentence isn't slow. |
| **LanguageAssets** | `AirTalk/Sources/LanguageAssets.swift`, `LanguageSetupView.swift` | Which languages the phone supports, and whether speech and translation models are installed. Speech models download through `AssetInventory`; translation models can only be downloaded through SwiftUI's `.translationTask`, so the setup screen does that part. |
| **ParticipantCopy** | `AirTalk/Sources/ParticipantCopy.swift` | Each person's half of the screen is in their own language: from the String Catalog when it has the language, otherwise machine-translated once on-device and cached. |
| **AirTalkCore** | `Packages/AirTalkCore/` | The logic that doesn't need a device, with unit tests: the speech detector, the language vote, utterance assembly, the echo guard, captions and language types. |

## One sentence, step by step

```mermaid
sequenceDiagram
    autonumber
    participant Mic as Mic tap (audio thread)
    participant E as LocalEngine
    participant SA as Transcribers (one per language)
    participant V as EnergyVAD
    participant U as UtteranceAssembler + LanguageVote
    participant T as OnDeviceTranslator
    participant I as Interpreter
    participant R as EarRouter / AudioIO

    Mic->>E: mic buffer + level
    E->>SA: same audio to every language's recognizer
    E->>V: level
    SA-->>E: final words with times and confidence (kept per language)
    V-->>E: speech ended (start, end), after 0.6 s of quiet
    E->>SA: finalize up to end + 0.15 s (waits at most 0.4 s)
    E->>U: each language's words between start and end
    U-->>E: language, speaker, text (+ the other languages' readings)
    E->>I: utterance event → new caption line
    E->>T: translate into the listener's language
    T-->>E: translation
    E->>I: translation event → caption filled in
    E->>R: speak into the listener's ear
    R-->>E: finished playing (echo guard released)
```

**How the vote decides** (`LanguageVote.decide`). Each language's recognizer writes *something* even for speech in the other language, but it does worse. Three signals measure how much worse:

| Signal | Weight | Idea |
|---|---|---|
| Recognizer confidence | 1 | Softmax over each lane's mean word confidence. |
| Text language | 2 | `NLLanguageRecognizer` reads every lane's transcript and says which language it looks like. |
| Coverage | 1 | The right recognizer usually transcribes the most letters. |

When the top two are within 0.1, the text signal decides. The winning language gives the speaker (`LanguagePair.role(speaking:)`) and the listener is the other person. If the winning recognizer wrote almost nothing (a single "Okay"), the next recognizer's text is used instead. On the EN/pt-BR test clips the vote picked the right language for 35 of 36 utterances.

**Hold-to-talk changes two steps.** With hold-to-talk on, the speech detector is ignored: an utterance is exactly a button hold plus 0.3 s after release (holds shorter than 0.3 s count as taps and are dropped), and the button says who is speaking, so the vote is skipped (`UtteranceAssembler.decide(…, speaker:)`).

**Echo guard.** Without earbuds the translation plays from the phone's speaker and the mic hears it. `EchoGuard` drops utterances that started while the phone was talking (plus 0.3 s). It's off when earbuds are connected and for button holds.

## Threads

- **Audio thread:** the mic tap calls `LocalEngine.feed`, which converts each buffer once per recognizer format, hands it to the recognizers and runs the speech detector. The shared state it touches (`feeds`, `vad`, the push-to-talk flag) is guarded by `feedLock`.
- **Main actor:** everything else in the app (`Interpreter`, `LocalEngine`'s decisions, `EarRouter`, the UI). Utterance ends go through an `AsyncStream`, so they're handled one at a time, in order.
- **Recognizer tasks:** one task per language reads final results into that language's `LaneBuffer`.

## Starting a session

1. `Interpreter.start` asks for microphone permission and checks the models (`LanguageAssets.check`). If anything is missing it opens the language setup screen instead of starting.
2. `AudioIO.start` configures the audio session (play-and-record, stereo Bluetooth out, built-in mic in) and starts the engine.
3. `LocalEngine.start` builds one recognizer per language for the current mic format and warms up translation. If iOS restarts the audio engine (AirPods connecting, for example), the recognizers are rebuilt for the new format.
4. Optionally, the ear check plays a chime and a short phrase in each person's ear, in their language.

## Testing

| What | Where | Needs |
|---|---|---|
| Unit tests: vote, speech detector, utterance assembly, captions, languages | `Packages/AirTalkCore/Tests` | macOS 26 (`swift test`) |
| The same recognize-and-vote pipeline over recorded clips | `local-lid` (`tools/local_lid/run.sh`) | macOS 26 |
| The app on a phone, clips played from the Mac's speakers | `tools/app_local_test.py` | iPhone, debug build |
| Audio routing and per-ear tests | `AudioLab/` | iPhone and AirPods |

The app layer (`Interpreter`, `LocalEngine`, `AudioIO`) has no unit tests yet; see [ROADMAP.md](../ROADMAP.md).
