import AirTalkCore
import AVFoundation
import Speech

/// Fully on-device interpreter (validated on device in the AudioLab T11 test, Stages 0–2):
/// one SpeechTranscriber per language on the same mic → EnergyVAD ends each utterance →
/// all analyzers force-finalized → UtteranceAssembler picks the language → TranslationSession →
/// the caller speaks the result into the listener's ear only.
@MainActor
final class LocalEngine: TranslationEngine {
    let capabilities = EngineCapabilities(canSwapLanguage: true, canPushToTalk: true)
    var onEvent: ((EngineEvent) -> Void)?
    /// Tests only ("-noEchoGuard"): treat output as earbuds so Mac-speaker clips aren't skipped.
    var ignoreEchoGuard = false
    var settings = UtteranceSettings()
    var log: (String) -> Void = { Log.info("local", $0) }

    private let translator: OnDeviceTranslator
    private var pair: LanguagePair?
    private weak var audio: AudioIO?
    private weak var router: EarRouter?

    init(translator: OnDeviceTranslator) { self.translator = translator }
    /// Push-to-talk: utterances are exactly the button holds, and the button says who speaks.
    /// The silence detector's events are ignored.
    var pushToTalk = false { didSet { feedLock.withLock { pushToTalkShared = pushToTalk } } }
    /// Speech still in the air when the button is let go: keep listening this long (s).
    var releaseTail = 0.3
    private var held: (role: Role, start: Double)?
    /// Silence that ends an utterance (seconds).
    var endSilence = 0.6 { didSet { feedLock.lock(); vad.config.endSilence = endSilence; feedLock.unlock() } }

    private final class Lane {
        let language: Language
        let analyzer: SpeechAnalyzer
        let input: AsyncStream<AnalyzerInput>.Continuation
        var buffer = LaneBuffer()
        var results: Task<Void, Never>?
        init(language: Language, analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>.Continuation) {
            self.language = language; self.analyzer = analyzer; self.input = input
        }
    }
    /// One lane per language in the pair.
    private var lanes: [Lane] = []
    private var echo = EchoGuard()
    private(set) var running = false
    private var starting = false
    private var restartWanted = false
    /// False after Stop, so a start still loading models doesn't come back to life.
    private var active = false
    /// Utterance ends are handled one at a time, in order.
    private var ends: AsyncStream<UtteranceEnd>.Continuation?
    private var endsTask: Task<Void, Never>?

    private struct UtteranceEnd { let start: Double, end: Double; let speaker: Role? }

    /// Mic → analyzers, grouped by audio format so each format is converted once (audio thread).
    private struct Feed {
        let converter: AVAudioConverter
        let format: AVAudioFormat
        var inputs: [AsyncStream<AnalyzerInput>.Continuation]
    }
    private let feedLock = NSLock()
    nonisolated(unsafe) private var feeds: [Feed] = []
    nonisolated(unsafe) private var vad = EnergyVAD()
    nonisolated(unsafe) private var pushToTalkShared = false

    func start(pair: LanguagePair, audio: AudioIO, router: EarRouter) async throws {
        self.pair = pair
        self.audio = audio
        self.router = router
        echo.reset()
        active = true
        audio.onMicBuffer = { [weak self] buffer, db in self?.feed(buffer, db: db) }
        // iOS restarts the audio engine on route changes; the mic format may change with it.
        audio.onRestart = { [weak self] in
            guard let self, self.active else { return }
            Task { try? await self.restartLanes() }
        }
        guard audio.micFormat != nil else { throw SessionFailure.micNotRunning }
        let (stream, continuation) = AsyncStream<UtteranceEnd>.makeStream()
        ends = continuation
        endsTask = Task { [weak self] in
            for await e in stream { await self?.utteranceEnded(start: e.start, end: e.end, speaker: e.speaker) }
        }
        onEvent?(.status(.preparing))
        try await restartLanes()
        onEvent?(.status(pushToTalk ? .holdToTalk : .listening))
    }

    /// (Re)builds the lanes for the current mic format. A request that arrives while a build is
    /// in flight is remembered and run right after it, so the newest mic format always wins.
    private func restartLanes() async throws {
        guard !starting else { restartWanted = true; return }
        starting = true
        defer { starting = false }
        repeat {
            restartWanted = false
            guard let format = audio?.micFormat, let pair else { throw SessionFailure.micNotRunning }
            try await startLanes(micFormat: format, pair: pair)
        } while restartWanted
    }

    private func startLanes(micFormat: AVAudioFormat, pair: LanguagePair) async throws {
        stopLanes()
        var newLanes: [Lane] = []
        var newFeeds: [Feed] = []
        for language in pair.lanes {
            let transcriber = SpeechTranscriber(locale: language.speechLocale, transcriptionOptions: [],
                                                reportingOptions: [.volatileResults],
                                                attributeOptions: [.audioTimeRange, .transcriptionConfidence])
            // LanguageAssets installs models before Start; this only runs if one went missing.
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                log("Downloading \(language.id) speech model…")
                onEvent?(.status(.downloading(language)))
                try await request.downloadAndInstall()
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw SessionFailure.noAudioFormat(language)
            }
            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.start(inputSequence: stream)
            let lane = Lane(language: language, analyzer: analyzer, input: continuation)
            lane.results = Task { [weak self, weak lane] in
                do {
                    for try await result in transcriber.results where result.isFinal {
                        guard let lane else { return }
                        lane.buffer.add(TimedWord.words(in: result.text), through: result.range.end.seconds)
                    }
                } catch {
                    self?.log("❌ \(language.id) transcriber: \(error.localizedDescription)")
                }
            }
            newLanes.append(lane)
            if let i = newFeeds.firstIndex(where: { $0.format == format }) {
                newFeeds[i].inputs.append(continuation)
            } else {
                guard let converter = AVAudioConverter(from: micFormat, to: format) else {
                    throw SessionFailure.noAudioFormat(language)
                }
                newFeeds.append(Feed(converter: converter, format: format, inputs: [continuation]))
            }
        }
        await translator.warmUp(pair: pair)
        guard active else {   // stopped while loading
            for lane in newLanes { lane.input.finish(); lane.results?.cancel(); let a = lane.analyzer; Task { await a.cancelAndFinishNow() } }
            throw CancellationError()
        }
        lanes = newLanes
        held = nil   // the audio clock restarts below
        feedLock.withLock {
            feeds = newFeeds
            vad.reset()
        }
        running = true
        log("Local engine started (\(pair.lanes.map(\.id).joined(separator: " ↔ ")))")
    }

    func stop() {
        active = false
        held = nil
        audio?.onMicBuffer = nil
        audio?.onRestart = nil
        ends?.finish()
        ends = nil
        endsTask?.cancel()
        endsTask = nil
        stopLanes()
    }

    private func stopLanes() {
        feedLock.lock(); feeds = []; feedLock.unlock()
        for lane in lanes {
            lane.input.finish()
            lane.results?.cancel()
            let analyzer = lane.analyzer
            Task { await analyzer.cancelAndFinishNow() }
        }
        lanes = []
        running = false
    }

    /// Mic tap (audio thread): feed every transcriber and run the VAD (AirTalkCore.EnergyVAD).
    nonisolated func feed(_ buffer: AVAudioPCMBuffer, db: Float) {
        feedLock.lock()
        guard !feeds.isEmpty else { feedLock.unlock(); return }
        for feed in feeds {
            guard let out = AudioBuffers.convert(buffer, with: feed.converter, to: feed.format), out.frameLength > 0 else { continue }
            for input in feed.inputs { input.yield(AnalyzerInput(buffer: out)) }
        }
        let events = vad.process(levelDB: db, duration: Double(buffer.frameLength) / buffer.format.sampleRate)
        let ignoreVAD = pushToTalkShared
        feedLock.unlock()
        if ignoreVAD { return }

        for event in events {
            switch event {
            case .began:
                DispatchQueue.main.async { MainActor.assumeIsolated { self.onEvent?(.speaking(true)) } }
            case let .ended(start, end, _):
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.onEvent?(.speaking(false))
                        self.ends?.yield(UtteranceEnd(start: start, end: end, speaker: nil))
                    }
                }
            }
        }
    }

    /// Audio time on the analyzers' timeline (seconds of mic audio fed since the lanes started).
    private var audioNow: Double { feedLock.withLock { vad.time } }

    /// Push-to-talk: `role` pressed their button.
    func pressBegan(_ role: Role) {
        guard running, pushToTalk else { return }
        if let previous = held, previous.role != role { pressEnded(previous.role) }
        held = (role, audioNow)
        onEvent?(.speaking(true))
    }

    /// Push-to-talk: `role` let go. The utterance ends a moment later so the last word isn't cut.
    func pressEnded(_ role: Role) {
        guard let press = held, press.role == role else { return }
        held = nil
        onEvent?(.speaking(false))
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.releaseTail ?? 0.3))
            guard let self, self.running else { return }
            let end = self.audioNow
            guard end - press.start >= 0.3 else { return }   // a tap, not speech
            self.ends?.yield(UtteranceEnd(start: press.start, end: end, speaker: role))
        }
    }

    private func utteranceEnded(start: Double, end: Double, speaker known: Role?) async {
        // Hold the lanes locally: Stop (or a restart) can replace `lanes` while we await below.
        let current = lanes
        guard let pair, !current.isEmpty else { return }
        let t0 = Date()
        let through = CMTime(seconds: end + settings.finalizeSlack, preferredTimescale: 1000)
        await withTaskGroup(of: Void.self) { group in
            for lane in current {
                let analyzer = lane.analyzer
                group.addTask { try? await analyzer.finalize(through: through) }
            }
        }
        // A model that heard nothing in its language never catches up, so cap the wait.
        let deadline = Date().addingTimeInterval(settings.finalizeWait)
        while !UtteranceAssembler.isCaughtUp(current.map(\.buffer), end: end, settings: settings) && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        guard running, lanes.first === current.first else { return }   // stopped or restarted meanwhile
        var words: [Language: [TimedWord]] = [:]
        for lane in current {
            words[lane.language] = lane.buffer.take(start: start, end: end, slack: settings.wordSlack)
        }

        // Echo guard: without earbuds our own speech comes out of the phone speaker.
        // A button hold is deliberate, so it's never treated as echo.
        let speechStartedAt = t0.addingTimeInterval(-endSilence - (end - start))
        let earbuds = ignoreEchoGuard || known != nil || (audio?.outputIsHeadphones ?? false)
        if echo.shouldIgnore(speechStartedAt: speechStartedAt, earbuds: earbuds) {
            log("ignored utterance overlapping our own speech (no earbuds)")
            return
        }
        guard let decision = UtteranceAssembler.decide(words, pair: pair, settings: settings, speaker: known) else {
            if known != nil { log("push-to-talk: nothing recognized in \(String(format: "%.1f", end - start)) s hold") }
            return
        }

        let id = UUID()
        let decideMs = Int(Date().timeIntervalSince(t0) * 1000)
        onEvent?(.utterance(id: id, speaker: decision.speaker, language: decision.language,
                            text: decision.text, alternates: decision.alternates))
        let listener = decision.speaker.other
        let from = decision.language, to = pair.language(of: listener)
        let direction = "\(from.code.uppercased())→\(to.code.uppercased())"
        log(String(format: "%@ %@ decided %d ms after %@ · \"%@\" (other models: %@)",
                   from.code.uppercased(), known == nil ? String(format: "P=%.2f", decision.probability) : "push-to-talk",
                   decideMs, known == nil ? "pause" : "release", decision.text,
                   decision.alternates.map { "\($0.language.code): \"\($0.text)\"" }.joined(separator: ", ")))

        do {
            let translated = try await translator.translate(decision.text, for: listener, pair: pair)
            guard running else { return }   // Stop while translating: don't speak
            onEvent?(.translation(id: id, text: translated))
            echo.playbackStarted()
            router?.speak(translated, language: to, to: listener, onFirstAudio: { [weak self] in
                guard let self else { return }
                let wait = known == nil ? self.endSilence : self.releaseTail
                self.log(String(format: "%@ spoken %.2f s after speech ended: %@",
                                direction, Date().timeIntervalSince(t0) + wait, translated))
            }, onFinished: { [weak self] in
                self?.echo.playbackEnded()
            })
        } catch {
            log("❌ Translation failed: \(error.localizedDescription) — \(from.id) → \(to.id) isn't downloaded")
        }
    }
}
