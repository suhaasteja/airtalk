import AirTalkCore
import AVFoundation
import Foundation

typealias Line = CaptionLine

/// Coordinates one conversation between the host (phone owner) and the guest: starts the
/// engine, turns its events into captions, and offers the fix actions. The engine does the listening
/// and translating; EarRouter decides which ear hears what; LanguageAssets owns the models.
@MainActor
final class Interpreter: ObservableObject {
    @Published private(set) var captions = CaptionStore()
    var lines: [Line] { captions.lines }
    @Published var running = false
    @Published private(set) var status = SessionStatus.idle
    @Published var route = ""
    @Published var micLevel: Float = -120
    @Published var startedAt: Date?
    @Published var speaking = false
    /// Whose ear is currently hearing a translation (drives the "Playing to them…" cue).
    @Published var playingTo: Role?
    @Published var headphonesConnected = true
    /// The two languages; remembered between launches.
    @Published var pair: LanguagePair { didSet { pairChanged(from: oldValue) } }
    @Published var hostEar: Ear = .left { didSet { router.hostEar = hostEar } }
    @Published var endSilence = 0.6 { didSet { local.endSilence = endSilence } }
    @Published var earCheckAtStart = true
    /// Hold-to-talk instead of pause detection. Remembered between launches.
    @Published var pushToTalk = UserDefaults.standard.bool(forKey: "pushToTalk") {
        didSet {
            local.pushToTalk = pushToTalk
            UserDefaults.standard.set(pushToTalk, forKey: "pushToTalk")
            if running, status == .holdToTalk || status == .listening {
                status = pushToTalk ? .holdToTalk : .listening
            }
            if !pushToTalk, let role = holding { talk(role, pressed: false) }
        }
    }
    /// Who is holding their talk button.
    @Published private(set) var holding: Role?
    var pushToTalkActive: Bool { pushToTalk && capabilities.canPushToTalk }
    /// Set when Start found missing models: the UI opens the language setup.
    @Published var needsSetup = false

    let assets = LanguageAssets()
    var capabilities: EngineCapabilities { engine.capabilities }

    private let audio = AudioIO()
    private let router: EarRouter
    private let translator = OnDeviceTranslator()
    private let local: LocalEngine
    private var engine: TranslationEngine { local }
    private var healthTimer: Timer?
    private var sessionStartHealth: Health.Snapshot?
    private var routeObserver: NSObjectProtocol?
    /// Machine-translated participant copy per language id, for languages the catalog lacks.
    @Published private var machineCopy: [String: [String: String]]

    private static let pairKey = "languagePair", copyKey = "machineCopy"

    init() {
        let defaults = UserDefaults.standard
        pair = defaults.data(forKey: Self.pairKey).flatMap { try? JSONDecoder().decode(LanguagePair.self, from: $0) }
            ?? .englishPortuguese
        machineCopy = defaults.dictionary(forKey: Self.copyKey) as? [String: [String: String]] ?? [:]
        router = EarRouter(audio: audio)
        local = LocalEngine(translator: translator)
        #if DEBUG
        local.ignoreEchoGuard = ProcessInfo.processInfo.arguments.contains("-noEchoGuard")
        #endif
        local.pushToTalk = pushToTalk
        router.onPlaying = { [weak self] listener in self?.playingTo = listener }
        local.onEvent = { [weak self] event in self?.handle(event) }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                try? self.audio.pinBuiltInMic()
                self.route = self.audio.routeSummary
                self.headphonesConnected = self.audio.outputIsHeadphones
                if self.running { Log.info("audio", "route changed: \(self.route)") }
            }
        }
    }

    // MARK: Languages

    /// Copy for one participant's pane and ear, in their language.
    func copy(for role: Role) -> ParticipantCopy {
        let language = pair.language(of: role)
        return ParticipantCopy(language, machine: machineCopy[language.id] ?? [:])
    }

    private func pairChanged(from old: LanguagePair) {
        guard pair != old else { return }
        if let data = try? JSONEncoder().encode(pair) { UserDefaults.standard.set(data, forKey: Self.pairKey) }
        Log.info("app", "languages: \(pair.host.id) ↔ \(pair.guest.id)")
        Task { await refreshReadiness() }
    }

    /// Re-checks the models for the current pair, and prepares screen text once translation works.
    @discardableResult
    func refreshReadiness() async -> LanguageAssets.Readiness {
        let readiness = await assets.check(pair)
        if readiness.translation.values.allSatisfy({ $0 == .installed }) { await prepareCopy() }
        return readiness
    }

    /// Machine-translates participant copy for a language the String Catalog doesn't cover,
    /// from the other participant's copy, using the pair's own on-device translation models.
    private func prepareCopy() async {
        for role in Role.allCases {
            let target = copy(for: role), source = copy(for: role.other)
            let missing = target.missingKeys
            guard !missing.isEmpty, source.isNative else { continue }
            var out = machineCopy[target.language.id] ?? [:]
            for key in missing {
                if let t = try? await translator.translate(source(key), for: role, pair: pair) { out[key] = t }
            }
            machineCopy[target.language.id] = out
            UserDefaults.standard.set(machineCopy, forKey: Self.copyKey)
            Log.info("app", "machine-translated screen text into \(target.language.id)")
        }
    }

    // MARK: Start / stop

    func start() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            status = .failed(.micPermissionDenied)
            return
        }
        let readiness = await refreshReadiness()
        guard readiness.isReady else {
            Log.info("app", "start: models missing for \(pair.host.id) ↔ \(pair.guest.id) — opening setup")
            needsSetup = true
            return
        }
        audio.onLevel = { [weak self] db in DispatchQueue.main.async { self?.micLevel = db } }
        do {
            try audio.start()
            running = true
            startedAt = Date()
            try await engine.start(pair: pair, audio: audio, router: router)
            route = audio.routeSummary
            headphonesConnected = audio.outputIsHeadphones
            Log.session("local session · \(pair.host.id) ↔ \(pair.guest.id) · \(pushToTalkActive ? "push-to-talk" : "pause \(endSilence)s") · host ear \(hostEar.rawValue) · \(route)")
            startHealthLog()
            if earCheckAtStart { await checkEars() }
        } catch is CancellationError {
            // Stopped while starting.
        } catch {
            stop()
            status = .failed(error as? SessionFailure ?? .other(error.localizedDescription))
            Log.info("app", "start failed: \(error.localizedDescription)")
        }
    }

    func stop() {
        if running { logSessionSummary() }
        healthTimer?.invalidate()
        local.stop()
        // The engine wires these; clear them here too so a failed start leaves nothing behind.
        audio.onMicBuffer = nil
        audio.onRestart = nil
        audio.stop()
        speaking = false
        holding = nil
        running = false
        startedAt = nil
        status = .stopped
    }

    func clear() { captions.clear() }

    /// Push-to-talk button pressed or released by `role`.
    func talk(_ role: Role, pressed: Bool) {
        guard running, pushToTalkActive else { return }
        if pressed {
            guard holding != role else { return }
            holding = role
            local.pressBegan(role)
        } else if holding == role {
            holding = nil
            local.pressEnded(role)
        }
    }
    func swapEars() { hostEar = hostEar.other }

    #if DEBUG
    /// Tests only: presses and releases the talk buttons on a schedule while a clip plays.
    func runPushToTalkScript(_ script: String) async {
        let holds = script.split(separator: ",").compactMap { item -> (Role, Double, Double)? in
            let parts = item.split(separator: "@")
            guard parts.count == 2, let role = Role(rawValue: String(parts[0])) else { return nil }
            let times = parts[1].split(separator: "-").compactMap { Double($0) }
            return times.count == 2 ? (role, times[0], times[1]) : nil
        }
        Log.info("app", "ptt-script start (\(holds.count) holds)")
        let t0 = Date()
        func wait(until t: Double) async { try? await Task.sleep(for: .seconds(max(0, t - Date().timeIntervalSince(t0)))) }
        for (role, start, end) in holds {
            await wait(until: start); talk(role, pressed: true)
            await wait(until: end); talk(role, pressed: false)
        }
    }
    #endif

    // MARK: Engine events → captions

    private func handle(_ event: EngineEvent) {
        captions.apply(event)
        switch event {
        case let .status(s):
            status = s
        case let .speaking(on):
            speaking = on
        case let .failed(reason):
            guard running else { return }
            stop()
            status = .failed(reason)
        case .utterance, .translation:
            break
        }
    }

    // MARK: Fixing mistakes

    /// The vote picked the wrong language: use the most likely other recognizer's transcript instead.
    func swapLanguage(_ line: Line) async {
        guard let alternate = line.alternates.first else { return }
        let speaker = pair.role(speaking: alternate.language) ?? line.speaker.other
        Log.info("fix", "wrong language swap: \"\(line.original)\" → \"\(alternate.text)\" (\(alternate.language.id))")
        let previous = Alternate(language: pair.language(of: line.speaker), text: line.original)
        await retranslate(line.id, text: alternate.text, speaker: speaker,
                          alternates: [previous] + line.alternates.dropFirst())
    }

    /// The words were misheard: translate the corrected text and play it again.
    func resend(_ line: Line, text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Log.info("fix", "edit & resend: \"\(line.original)\" → \"\(trimmed)\"")
        await retranslate(line.id, text: trimmed, speaker: line.speaker, alternates: line.alternates)
    }

    /// Tap a card: play its translation again into the listener's ear.
    func repeatTranslation(_ line: Line) {
        guard !line.translation.isEmpty else { return }
        let listener = line.speaker.other
        router.speak(line.translation, language: pair.language(of: listener), to: listener)
    }

    private func retranslate(_ id: UUID, text: String, speaker: Role, alternates: [Alternate]) async {
        guard lines.contains(where: { $0.id == id }) else { return }
        captions.update(id) { $0.speaker = speaker; $0.original = text; $0.alternates = alternates; $0.translation = "…" }
        let listener = speaker.other
        do {
            let translated = try await translator.translate(text, for: listener, pair: pair)
            captions.setTranslation(translated, for: id)
            router.speak(translated, language: pair.language(of: listener), to: listener)
        } catch {
            captions.update(id) { $0.translation = "" }
            status = .failed(.translationUnavailable(from: pair.language(of: speaker), to: pair.language(of: listener)))
            Log.info("fix", "retranslate failed: \(error.localizedDescription)")
        }
    }

    // MARK: Ear check

    /// Chime + a short phrase in each ear, in that person's language, so a swapped pair is obvious.
    func checkEars() async {
        guard audio.micFormat != nil, audio.outputIsHeadphones else { return }
        let previous = status
        status = .checkingEars
        for listener in [Role.guest, .host] {
            router.chime(to: listener)
            try? await Task.sleep(for: .milliseconds(450))
            await router.speakAndWait(copy(for: listener).earCheck(listener), language: pair.language(of: listener), to: listener)
        }
        if status == .checkingEars { status = previous }
    }

    // MARK: Health log

    /// Battery / heat / CPU / memory every minute while a session runs.
    private func startHealthLog() {
        sessionStartHealth = Health.snapshot()
        Log.info("health", "start · " + Health.describe(sessionStartHealth!))
        healthTimer?.invalidate()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { Log.info("health", Health.describe(Health.snapshot())) }
        }
    }

    private func logSessionSummary() {
        let end = Health.snapshot()
        var summary = "stopped after \(lines.count) lines"
        if let start = sessionStartHealth, let began = startedAt {
            let minutes = Date().timeIntervalSince(began) / 60
            let drop = Double(start.battery - end.battery) * 100
            summary += String(format: " · %.1f min · battery −%.0f%% (%.1f%%/10 min)%@ · %@",
                              minutes, drop, minutes > 0 ? drop / minutes * 10 : 0,
                              start.charging || end.charging ? " ⚠️ was charging" : "", Health.describe(end))
        }
        Log.session(summary)
    }
}
