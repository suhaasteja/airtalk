import AirTalkCore
import AVFoundation

/// iPhone built-in mic in, AirPods (A2DP stereo) out, with each translation stream hard-panned to one ear.
/// Verified on device (AudioLab test app, since retired): the AirPods mic (HFP) collapses output to mono, so it must stay unused.
final class AudioIO {
    var onLevel: ((Float) -> Void)? { get { callbacks.value.level } set { callbacks.withLock { $0.level = newValue } } }
    /// Raw mic buffers with their level in dB. Called on the audio thread.
    var onMicBuffer: ((AVAudioPCMBuffer, Float) -> Void)? { get { callbacks.value.buffer } set { callbacks.withLock { $0.buffer = newValue } } }
    /// Set on the main thread, called on the audio thread.
    private let callbacks = Locked<(level: ((Float) -> Void)?, buffer: ((AVAudioPCMBuffer, Float) -> Void)?)>((nil, nil))
    /// Called on the main thread after iOS stopped the engine (route/config change) and we restarted it.
    var onRestart: (() -> Void)?

    private var engine = AVAudioEngine()
    private let players: [Ear: AVAudioPlayerNode] = [.left: AVAudioPlayerNode(), .right: AVAudioPlayerNode()]
    private let stereo = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private let mono48 = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    private var configObserver: NSObjectProtocol?
    private var restartPending = false
    private var synths: [ObjectIdentifier: AVSpeechSynthesizer] = [:]
    private(set) var micFormat: AVAudioFormat?

    func start() throws {
        // iOS stops AVAudioEngine when the hardware route changes (e.g. AirPods connect) — restart it.
        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
            ) { [weak self] _ in
                // iOS often posts several of these in a row; restart once, after things settle.
                guard let self, self.micFormat != nil, !self.restartPending else { return }
                self.restartPending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self.restartPending = false
                    guard self.micFormat != nil else { return }
                    Log.info("audio", "engine stopped by route change — restarting; route now: \(self.routeSummary)")
                    self.engine.inputNode.removeTap(onBus: 0)
                    self.engine.stop()
                    try? self.start()
                    self.onRestart?()
                }
            }
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP])
        try session.setActive(true)
        try pinBuiltInMic()

        // A node can only belong to one engine: detach the players from the previous one first.
        for player in players.values { player.engine?.detach(player) }
        engine = AVAudioEngine()
        for player in players.values {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: stereo)
        }
        let input = engine.inputNode
        let micFormat = input.outputFormat(forBus: 0)
        self.micFormat = micFormat
        input.installTap(onBus: 0, bufferSize: 1024, format: micFormat) { [weak self] buffer, _ in
            self?.handleMic(buffer)
        }
        engine.prepare()
        try engine.start()
        players.values.forEach { $0.play() }
    }

    func stop() {
        micFormat = nil
        engine.inputNode.removeTap(onBus: 0)
        players.values.forEach { $0.stop() }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// iOS may move input to the AirPods after a route change — keep it on the iPhone mic.
    func pinBuiltInMic() throws {
        let session = AVAudioSession.sharedInstance()
        guard session.currentRoute.inputs.first?.portType != .builtInMic,
              let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else { return }
        try session.setPreferredInput(builtIn)
    }

    var routeSummary: String {
        let route = AVAudioSession.sharedInstance().currentRoute
        let input = route.inputs.map(\.portName).joined(separator: ", ")
        let output = route.outputs.map { "\($0.portName) (\($0.portType == .bluetoothA2DP ? "stereo" : $0.portType.rawValue))" }
            .joined(separator: ", ")
        return "Mic: \(input.isEmpty ? "none" : input) · Out: \(output.isEmpty ? "none" : output)"
    }

    private func handleMic(_ buffer: AVAudioPCMBuffer) {
        let db = AudioBuffers.levelDB(buffer)
        let cb = callbacks.value
        cb.level?(db)
        cb.buffer?(buffer, db)
    }

    /// The best installed voice for a language (Enhanced/Premium when the user downloaded one),
    /// falling back to another region of the same language (es-US → es-MX).
    static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices()
        let code = Locale.Language(identifier: language).languageCode
        let exact = all.filter { $0.language == language }
        let candidates = exact.isEmpty ? all.filter { Locale.Language(identifier: $0.language).languageCode == code } : exact
        return candidates.max(by: { $0.quality.rawValue < $1.quality.rawValue })
    }

    /// Speaks text with an on-device voice into one ear. On the main thread: `onFirstAudio` when
    /// sound starts, `onFinished` when the last sample has played (or at once if nothing can play).
    /// Returns false when there's no voice for the language.
    @discardableResult
    func speak(_ text: String, language: String, to side: Ear,
               onFirstAudio: (() -> Void)? = nil, onFinished: (() -> Void)? = nil) -> Bool {
        guard let voice = Self.bestVoice(for: language) else {
            Log.info("audio", "no voice for \(language)")
            DispatchQueue.main.async { onFinished?() }
            return false
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let synth = AVSpeechSynthesizer()
        let key = ObjectIdentifier(synth)
        synths[key] = synth
        let target = mono48
        var converter: AVAudioConverter?   // one per utterance so the resampler keeps state
        var first = true
        // Counts buffers still playing; fires onFinished once synthesis ended and all have played.
        let playback = Locked((outstanding: 0, synthesized: false, done: false))
        let finishIfDone = {
            let fire = playback.withLock { p -> Bool in
                guard p.synthesized, p.outstanding == 0, !p.done else { return false }
                p.done = true
                return true
            }
            if fire { DispatchQueue.main.async { onFinished?() } }
        }
        synth.write(utterance) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                DispatchQueue.main.async { self?.synths[key] = nil }   // end marker
                playback.withLock { $0.synthesized = true }
                finishIfDone()
                return
            }
            if converter == nil { converter = AVAudioConverter(from: pcm.format, to: target) }
            guard let self, let conv = converter, let mono = AudioBuffers.convert(pcm, with: conv, to: target),
                  mono.frameLength > 0 else { return }
            playback.withLock { $0.outstanding += 1 }
            let scheduled = self.schedule(mono, to: side) {
                playback.withLock { $0.outstanding -= 1 }
                finishIfDone()
            }
            if !scheduled { playback.withLock { $0.outstanding -= 1 } }
            if first {
                first = false
                DispatchQueue.main.async { onFirstAudio?() }
            }
        }
        return true
    }

    /// A soft two-note chime in one ear.
    func chime(to side: Ear) {
        let rate = 48_000.0, seconds = 0.36
        let frames = AVAudioFrameCount(rate * seconds)
        guard let buf = AVAudioPCMBuffer(pcmFormat: mono48, frameCapacity: frames) else { return }
        buf.frameLength = frames
        let p = buf.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let freq = t < seconds / 2 ? 880.0 : 1320.0
            let local = t.truncatingRemainder(dividingBy: seconds / 2)
            let envelope = min(1, local / 0.01) * exp(-local * 14)
            p[i] = Float(sin(2 * .pi * freq * t) * 0.25 * envelope)
        }
        schedule(buf, to: side)
    }

    var outputIsHeadphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones].contains($0.portType)
        }
    }

    /// `played` fires (on an audio thread) once the buffer has actually been heard.
    @discardableResult
    private func schedule(_ mono: AVAudioPCMBuffer, to side: Ear, played: (() -> Void)? = nil) -> Bool {
        guard let out = AudioBuffers.panned(mono, to: side, format: stereo), let player = players[side] else { return false }
        if let played {
            player.scheduleBuffer(out, completionCallbackType: .dataPlayedBack) { _ in played() }
        } else {
            player.scheduleBuffer(out, completionHandler: nil)
        }
        return true
    }

}
