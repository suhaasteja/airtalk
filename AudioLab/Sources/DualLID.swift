import AirTalkCore
import AVFoundation
import NaturalLanguage
import Speech
import Translation
import UIKit

typealias LIDWord = TimedWord

struct LIDUtterance: Identifiable {
    let id = UUID()
    let start: Double, end: Double
    let enText: String, ptText: String
    let enConf: Double?, ptConf: Double?
    let pPT: Double
    let votes: String
    let decideMs: Int
    var translation = ""
    var timing = ""
    var language: String { pPT >= 0.5 ? "pt" : "en" }
    var sourceText: String { language == "pt" ? ptText : enText }
}

/// T11: en-US and pt-BR SpeechTranscribers on the same live mic. An energy VAD ends each utterance,
/// both analyzers are force-finalized at that point, and a 3-way vote (confidence, text language,
/// coverage) labels the utterance. Same logic as tools/local_lid (Stage 0 on the Mac).
@MainActor
final class DualLID: ObservableObject {
    @Published var running = false
    @Published var starting = false
    @Published var speaking = false
    @Published var liveEN = ""
    @Published var livePT = ""
    @Published var utterances: [LIDUtterance] = []
    @Published var health = ""
    /// Stage 2: translate each utterance on-device and speak it into the listener's ear.
    @Published var translateAndSpeak = true
    /// Silence that ends an utterance (adjustable in the UI).
    @Published var endSilence = 0.6 { didSet { feedLock.lock(); vad.config.endSilence = endSilence; feedLock.unlock() } }
    /// Plays text into one ear: (text, voice language, ear, onFirstAudio). Wired to AudioLab.speak.
    var speak: ((String, String, LabEar, @escaping () -> Void) -> Void)?
    /// True when output goes to earbuds; otherwise our own TTS can leak into the mic.
    var outputIsHeadphones: () -> Bool = { true }
    var log: (String) -> Void = { print("[T11] \($0)") }


    private final class Lane {
        let isEnglish: Bool
        let analyzer: SpeechAnalyzer
        let input: AsyncStream<AnalyzerInput>.Continuation
        var words: [LIDWord] = []
        var finalizedThrough: Double = 0
        var results: Task<Void, Never>?
        init(isEnglish: Bool, analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>.Continuation) {
            self.isEnglish = isEnglish; self.analyzer = analyzer; self.input = input
        }
    }
    private var lanes: [Lane] = []
    private var healthTimer: Timer?
    private var startedAt = Date()

    // Audio-thread state, guarded by feedLock.
    private let feedLock = NSLock()
    nonisolated(unsafe) private var vad = EnergyVAD()
    nonisolated(unsafe) private var feeds: [(AsyncStream<AnalyzerInput>.Continuation, AVAudioConverter, AVAudioFormat)] = []

    private var toPortuguese: TranslationSession?
    private var toEnglish: TranslationSession?
    /// Wall-clock time until which our own speech may be playing out loud (echo guard without earbuds).
    private var ownSpeechUntil = Date.distantPast

    func start(micFormat: AVAudioFormat) async {
        guard !starting else { return }
        starting = true
        defer { starting = false }
        stop()
        var newLanes: [Lane] = []
        var newFeeds: [(AsyncStream<AnalyzerInput>.Continuation, AVAudioConverter, AVAudioFormat)] = []
        for (id, isEnglish) in [("en_US", true), ("pt_BR", false)] {
            let transcriber = SpeechTranscriber(locale: Locale(identifier: id), transcriptionOptions: [],
                                                reportingOptions: [.volatileResults],
                                                attributeOptions: [.audioTimeRange, .transcriptionConfidence])
            do {
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    log("Downloading \(id) model…")
                    try await request.downloadAndInstall()
                }
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
                      let converter = AVAudioConverter(from: micFormat, to: format) else {
                    log("❌ No audio format for \(id)"); return
                }
                let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                try await analyzer.start(inputSequence: stream)
                let lane = Lane(isEnglish: isEnglish, analyzer: analyzer, input: continuation)
                lane.results = Task { [weak self, weak lane] in
                    do {
                        for try await result in transcriber.results {
                            guard let self, let lane else { return }
                            if result.isFinal {
                                lane.words += TimedWord.words(in: result.text)
                                lane.finalizedThrough = max(lane.finalizedThrough, result.range.end.seconds)
                                if lane.isEnglish { self.liveEN = "" } else { self.livePT = "" }
                            } else {
                                let text = String(result.text.characters)
                                if lane.isEnglish { self.liveEN = text } else { self.livePT = text }
                            }
                        }
                    } catch {
                        self?.log("❌ \(id) results: \(error.localizedDescription)")
                    }
                }
                newLanes.append(lane)
                newFeeds.append((continuation, converter, format))
            } catch {
                log("❌ Could not start \(id): \(error.localizedDescription)")
                return
            }
        }
        lanes = newLanes
        feedLock.lock()
        feeds = newFeeds
        vad.reset()
        feedLock.unlock()
        utterances = []
        // On-device translation sessions (languages were downloaded in T8).
        toPortuguese = TranslationSession(installedSource: Locale.Language(identifier: "en"),
                                          target: Locale.Language(identifier: "pt-BR"))
        toEnglish = TranslationSession(installedSource: Locale.Language(identifier: "pt-BR"),
                                       target: Locale.Language(identifier: "en"))
        startedAt = Date()
        running = true
        startHealth()
        log("T11 started: en_US + pt_BR transcribers running on the live mic")
    }

    func stop() {
        feedLock.lock(); feeds = []; feedLock.unlock()
        for lane in lanes {
            lane.input.finish()
            lane.results?.cancel()
            let analyzer = lane.analyzer
            Task { await analyzer.cancelAndFinishNow() }
        }
        lanes = []
        healthTimer?.invalidate()
        if running { log("T11 stopped after \(utterances.count) utterances") }
        running = false
        speaking = false
        liveEN = ""; livePT = ""
    }

    /// Called from the mic tap (audio thread) with every buffer and its level.
    nonisolated func feed(_ buffer: AVAudioPCMBuffer, db: Float) {
        feedLock.lock()
        guard !feeds.isEmpty else { feedLock.unlock(); return }
        for (input, converter, format) in feeds {
            if let out = AudioLab.convert(buffer, with: converter, to: format), out.frameLength > 0 {
                input.yield(AnalyzerInput(buffer: out))
            }
        }
        let events = vad.process(levelDB: db, duration: Double(buffer.frameLength) / buffer.format.sampleRate)
        feedLock.unlock()

        for event in events {
            switch event {
            case .began:
                DispatchQueue.main.async { self.speaking = true }
            case let .ended(start, end, _):
                DispatchQueue.main.async {
                    self.speaking = false
                    Task { await self.utteranceEnded(start: start, end: end) }
                }
            }
        }
    }

    private func utteranceEnded(start: Double, end: Double) async {
        let current = lanes   // Stop can replace `lanes` while we await
        guard current.count == 2 else { return }
        let t0 = Date()
        let through = CMTime(seconds: end + 0.15, preferredTimescale: 1000)
        let a = current[0].analyzer, b = current[1].analyzer
        async let fa: Void = { try? await a.finalize(through: through) }()
        async let fb: Void = { try? await b.finalize(through: through) }()
        _ = await (fa, fb)
        // Wait until both lanes have actually delivered finals up to the utterance end (max 0.4 s).
        let target = end - 0.2
        let deadline = Date().addingTimeInterval(0.4)   // a model that heard no words in its language never "catches up"
        while current.contains(where: { $0.finalizedThrough < target }) && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        let lagging = current.filter { $0.finalizedThrough < target }.map { $0.isEnglish ? "en" : "pt" }
        if !lagging.isEmpty { log("⚠️ finals late from \(lagging.joined(separator: ",")) model") }

        func take(_ lane: Lane) -> [LIDWord] {
            let inside = lane.words.filter { w in let m = (w.start + w.end) / 2; return m >= start - 0.15 && m <= end + 0.15 }
            lane.words.removeAll { $0.end <= end + 0.15 }
            return inside
        }
        guard running, lanes.first === current[0] else { return }
        let en = take(current[0]), pt = take(current[1])
        guard !en.isEmpty || !pt.isEmpty else { return }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        let u = Self.decide(start: start, end: end, en: en, pt: pt, ms: ms)
        utterances.insert(u, at: 0)
        if utterances.count > 50 { utterances.removeLast() }
        log(String(format: "%@ %.1f–%.1fs P(pt)=%.2f [%@] decided %d ms after %.1fs pause · EN: %@ · PT: %@",
                   u.language == "pt" ? "🇧🇷" : "🇺🇸", start, end, u.pPT, u.votes, ms, endSilence, u.enText, u.ptText))
        if translateAndSpeak { await translateAndPlay(u, pauseDetectedAt: t0, speechSeconds: end - start) }
    }

    /// Stage 2: translate on-device, then speak into the listener's ear only —
    /// Portuguese speech → English in the LEFT ear (the English speaker), English speech → Portuguese in the RIGHT ear (the Portuguese speaker).
    private func translateAndPlay(_ u: LIDUtterance, pauseDetectedAt t0: Date, speechSeconds: Double) async {
        // Echo guard: without earbuds, our own TTS comes out of the phone and is heard by the mic.
        let speechStartedAt = t0.addingTimeInterval(-endSilence - speechSeconds)
        if !outputIsHeadphones(), speechStartedAt < ownSpeechUntil {
            log("🔇 ignored utterance that overlapped our own speech (no earbuds connected)")
            return
        }
        // Strip stray leading/trailing punctuation the transcriber emits around pauses (",...." etc.).
        let source = u.sourceText.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        guard source.filter(\.isLetter).count >= 2 else { return }
        let toPT = u.language == "en"
        guard let session = toPT ? toPortuguese : toEnglish else { return }
        let started = Date()
        do {
            let response = try await session.translate(source)
            let translateMs = Int(Date().timeIntervalSince(started) * 1000)
            let text = response.targetText
            let ear: LabEar = toPT ? .right : .left
            if let i = utterances.firstIndex(where: { $0.id == u.id }) { utterances[i].translation = text }
            ownSpeechUntil = Date().addingTimeInterval(0.5 + Double(text.count) * 0.075)
            speak?(text, toPT ? "pt-BR" : "en-US", ear) { [weak self] in
                guard let self else { return }
                let afterPause = Int(Date().timeIntervalSince(t0) * 1000)
                let afterSpeech = Date().timeIntervalSince(t0) + self.endSilence
                let timing = String(format: "decide %d + translate %d ms → audio %d ms after pause · %.2f s after speech ended",
                                    u.decideMs, translateMs, afterPause, afterSpeech)
                if let i = self.utterances.firstIndex(where: { $0.id == u.id }) { self.utterances[i].timing = timing }
                self.log(String(format: "🔊 %@ → %@ ear · %.2fs after speech ended · %@ · \"%@\"",
                                toPT ? "EN→PT" : "PT→EN", ear.rawValue, afterSpeech, timing, text))
            }
        } catch {
            log("❌ Translation failed (\(toPT ? "en→pt" : "pt→en")): \(error.localizedDescription) — run T8 once to download languages")
        }
    }

    private func startHealth() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let battery0 = UIDevice.current.batteryLevel
        healthTimer?.invalidate()
        let report = { [weak self] in
            guard let self else { return }
            let thermal: String = switch ProcessInfo.processInfo.thermalState {
            case .nominal: "nominal"; case .fair: "fair"; case .serious: "SERIOUS"; case .critical: "CRITICAL"
            @unknown default: "?"
            }
            let minutes = Date().timeIntervalSince(self.startedAt) / 60
            let battery = UIDevice.current.batteryLevel
            let drain = battery0 >= 0 && battery >= 0 ? String(format: " (−%.0f%% since start)", (battery0 - battery) * 100) : ""
            let charging = [.charging, .full].contains(UIDevice.current.batteryState) ? " ⚡︎charging" : ""
            self.health = String(format: "%.1f min · thermal %@ · battery %.0f%%%@%@", minutes, thermal, battery * 100, drain, charging)
        }
        report()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated {
                report()
                if Int(Date().timeIntervalSince(self.startedAt)) % 60 < 15 { self.log("Health: \(self.health)") }
            }
        }
    }

    // MARK: - Decision (AirTalkCore.LanguageVote — the same vote the app ships)

    nonisolated static func decide(start: Double, end: Double, en: [LIDWord], pt: [LIDWord], ms: Int) -> LIDUtterance {
        let r = LanguageVote(first: .english, second: .portuguese).decide(first: en, second: pt)
        let tag = { (name: String, v: Double?) in v.map { "\(name):\($0 >= 0.5 ? "pt" : "en")" } ?? "\(name):–" }
        let votes = [tag("conf", r.confidenceVote), tag("text", r.textVote), tag("cover", r.coverageVote)].joined(separator: " ")
        return LIDUtterance(start: start, end: end, enText: LanguageVote.join(en), ptText: LanguageVote.join(pt),
                            enConf: LanguageVote.meanConfidence(en), ptConf: LanguageVote.meanConfidence(pt),
                            pPT: r.pSecond, votes: votes, decideMs: ms)
    }
}
