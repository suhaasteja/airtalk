import AVFoundation
import Foundation
import Speech
import UIKit

enum LabEar: String, CaseIterable { case left = "LEFT", right = "RIGHT", both = "BOTH" }

/// The three audio-session setups the device tests compare.
enum SessionMode: String, CaseIterable, Identifiable {
    case playbackOnly = "Play only"
    case phoneMicA2DP = "iPhone mic"
    case airpodsMicHFP = "AirPods mic"

    var id: String { rawValue }
    var usesMic: Bool { self != .playbackOnly }
}

@MainActor
final class AudioLab: ObservableObject {
    @Published var mode: SessionMode = .phoneMicA2DP
    @Published var routeText = "—"
    @Published var micLevelDB: Float = -120
    @Published var isRecording = false
    @Published var hasRecording = false
    @Published var transcript = ""
    @Published var transcribingLocale: String?
    @Published var log: [String] = []

    private var engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let stereo = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private let mono = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    // Shared with the real-time mic tap; guarded by `tapLock`.
    private let tapLock = NSLock()
    nonisolated(unsafe) private var recordFile: AVAudioFile?
    nonisolated(unsafe) private var peakDB: Float = -120
    nonisolated(unsafe) private var micBufferCount = 0
    nonisolated(unsafe) private var analyzerInput: AsyncStream<AnalyzerInput>.Continuation?
    nonisolated(unsafe) private var analyzerConverter: AVAudioConverter?
    nonisolated(unsafe) private var analyzerFormat: AVAudioFormat?
    /// Extra consumer of every mic buffer and its level (T11 dual transcriber). Called on the audio thread.
    nonisolated(unsafe) var micSink: ((AVAudioPCMBuffer, Float) -> Void)?

    private var analyzer: SpeechAnalyzer?
    private var restartPending = false
    /// Called after the engine was restarted (the mic format may have changed).
    var onEngineRestart: (() -> Void)?
    private var heartbeat: Timer?
    private var recordingURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("audiolab-recording.caf")
    }

    init() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
            MainActor.assumeIsolated {
                self?.say("Route changed (reason \(reason.map(String.init(describing:)) ?? "\(raw)"))")
                self?.enforceBuiltInMic()
                self?.refreshRoute()
            }
        }
        // iOS stops AVAudioEngine when the hardware route/config changes (e.g. AirPods connect) — restart it.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.restartPending else { return }
                self.restartPending = true
                self.say("Audio engine stopped by a route change — restarting")
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    let sink = self.micSink
                    await self.apply(self.mode)
                    self.micSink = sink
                    self.restartPending = false
                    self.onEngineRestart?()
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                self?.say("Audio interruption: \(raw == 1 ? "began" : "ended")")
            }
        }
    }

    // MARK: - Logging

    func say(_ message: String) {
        let stamp = Date().formatted(.dateTime.hour().minute().second())
        let line = "\(stamp)  \(message)"
        log.insert(line, at: 0)
        print("[AudioLab] \(message)")
    }

    // MARK: - Session (T2, T3, T4)

    func apply(_ newMode: SessionMode) async {
        mode = newMode
        stopEngine()
        let session = AVAudioSession.sharedInstance()
        do {
            switch newMode {
            case .playbackOnly:
                try session.setCategory(.playback, mode: .default)
            case .phoneMicA2DP:
                try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP])
            case .airpodsMicHFP:
                try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
            }
            try session.setActive(true)
            if newMode.usesMic {
                guard await AVAudioApplication.requestRecordPermission() else {
                    say("❌ Microphone permission denied — enable it in Settings › AudioLab")
                    return
                }
                if newMode == .phoneMicA2DP {
                    let builtIn = session.availableInputs?.first { $0.portType == .builtInMic }
                    try session.setPreferredInput(builtIn)
                } else {
                    let bt = session.availableInputs?.first { $0.portType == .bluetoothHFP }
                    if let bt { try session.setPreferredInput(bt) } else { say("⚠️ No AirPods mic (HFP) input available") }
                }
            }
            try startEngine()
            say("Session → \(newMode.rawValue)")
        } catch {
            say("❌ Session setup failed: \(error.localizedDescription)")
        }
        refreshRoute()
    }

    /// iOS may move input back to the AirPods after a route change; pin it to the iPhone mic in A2DP mode.
    private func enforceBuiltInMic() {
        guard mode == .phoneMicA2DP else { return }
        let s = AVAudioSession.sharedInstance()
        guard s.currentRoute.inputs.first?.portType != .builtInMic,
              let builtIn = s.availableInputs?.first(where: { $0.portType == .builtInMic }) else { return }
        try? s.setPreferredInput(builtIn)
        say("Re-pinned input to iPhone mic")
    }

    func refreshRoute() {
        let s = AVAudioSession.sharedInstance()
        let ins = s.currentRoute.inputs.map { "\($0.portName) [\($0.portType.rawValue), \($0.channels?.count ?? 0)ch]" }
        let outs = s.currentRoute.outputs.map { "\($0.portName) [\($0.portType.rawValue), \($0.channels?.count ?? 0)ch]" }
        routeText = """
        IN:  \(ins.isEmpty ? "none" : ins.joined(separator: ", "))
        OUT: \(outs.isEmpty ? "none" : outs.joined(separator: ", "))
        Category: \(s.category.rawValue.replacingOccurrences(of: "AVAudioSessionCategory", with: ""))
        Output channels: \(s.outputNumberOfChannels) · Input channels: \(s.inputNumberOfChannels) · \(Int(s.sampleRate)) Hz
        """
    }

    private func startEngine() throws {
        engine = AVAudioEngine()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: stereo)
        if mode.usesMic { installMicTap() }
        engine.prepare()
        try engine.start()
        startHeartbeat()
    }

    private func stopEngine() {
        stopTranscribing()
        heartbeat?.invalidate()
        if engine.isRunning {
            if mode.usesMic || engine.attachedNodes.contains(engine.inputNode) {
                engine.inputNode.removeTap(onBus: 0)
            }
            player.stop()
            engine.stop()
        }
        if engine.attachedNodes.contains(player) { engine.detach(player) }
        isRecording = false
    }

    // MARK: - Mic tap (level meter, recording, transcription feed, T10 heartbeat)

    private func installMicTap() {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.handleMic(buffer)
        }
    }

    nonisolated private func handleMic(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let db = 10 * log10(max(sum / Float(max(n, 1)), 1e-12))

        tapLock.lock()
        micBufferCount += 1
        peakDB = max(peakDB, db)
        if let file = recordFile { try? file.write(from: buffer) }
        if let cont = analyzerInput, let conv = analyzerConverter, let fmt = analyzerFormat,
           let converted = Self.convert(buffer, with: conv, to: fmt) {
            cont.yield(AnalyzerInput(buffer: converted))
        }
        tapLock.unlock()

        micSink?(buffer, db)
        DispatchQueue.main.async { [weak self] in self?.micLevelDB = db }
    }

    /// Format of the live mic, when a mic mode is running.
    var outputIsHeadphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones].contains($0.portType)
        }
    }

    var micFormat: AVAudioFormat? {
        mode.usesMic && engine.isRunning ? engine.inputNode.outputFormat(forBus: 0) : nil
    }

    /// Logs every 5 s how many mic buffers arrived — lock the screen and check it keeps counting (T10).
    private func startHeartbeat() {
        heartbeat?.invalidate()
        guard mode.usesMic else { return }
        var last = 0
        heartbeat = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.tapLock.lock(); let count = self.micBufferCount; self.tapLock.unlock()
                let state = UIApplication.shared.applicationState == .background ? "BACKGROUND" : "foreground"
                self.say("♥ mic alive (\(state)): +\(count - last) buffers")
                last = count
            }
        }
    }

    // MARK: - Tones & voices (T1, T2, T4, T9)

    func playTone(_ ear: LabEar, seconds: Double = 1.5) {
        let freq: Double = ear == .left ? 440 : ear == .right ? 660 : 550
        let frames = AVAudioFrameCount(48_000 * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frames)!
        buf.frameLength = frames
        let p = buf.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / 48_000
            let fade = min(1, min(t, seconds - t) / 0.05)
            p[i] = Float(sin(2 * .pi * freq * t) * 0.3 * fade)
        }
        play(buf, ear: ear, label: "Tone \(Int(freq)) Hz")
    }

    /// Synthesizers still rendering. One per utterance so translations for both ears can overlap.
    private var activeSynths: [ObjectIdentifier: AVSpeechSynthesizer] = [:]

    func speak(_ text: String, language: String, ear: LabEar, onFirstAudio: (() -> Void)? = nil) {
        guard let voice = AVSpeechSynthesisVoice(language: language) else {
            say("❌ No voice installed for \(language)")
            return
        }
        let synth = AVSpeechSynthesizer()
        let key = ObjectIdentifier(synth)
        activeSynths[key] = synth
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let target = mono
        let label = "Voice \(language) (\(voice.name), \(voice.quality == .default ? "compact" : "enhanced"))"
        // Stream each chunk to the player as it is synthesized, through ONE converter per utterance
        // so the resampler keeps its state (a fresh converter per chunk causes crackles).
        // Zero-length buffers are end markers and can arrive more than once — ignore them.
        var converter: AVAudioConverter?
        var first = true
        synth.write(utterance) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                DispatchQueue.main.async { self?.activeSynths[key] = nil }   // end marker: release
                return
            }
            if converter == nil { converter = AVAudioConverter(from: pcm.format, to: target) }
            // The resampler can return an empty first chunk while it primes — skip those.
            guard let conv = converter, let chunk = Self.convert(pcm, with: conv, to: target),
                  chunk.frameLength > 0 else { return }
            let isFirst = first
            first = false
            DispatchQueue.main.async {
                self?.play(chunk, ear: ear, label: isFirst ? label : nil)
                if isFirst { onFirstAudio?() }
            }
        }
    }

    func listVoices() {
        for lang in ["en-US", "pt-BR"] {
            let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == lang }
            let names = voices.map { v -> String in
                let q = v.quality == .premium ? "premium" : v.quality == .enhanced ? "enhanced" : "default"
                return "\(v.name) (\(q))"
            }
            say("Voices \(lang): \(names.isEmpty ? "NONE" : names.joined(separator: ", "))")
        }
    }

    private func play(_ monoBuffer: AVAudioPCMBuffer?, ear: LabEar, label: String?) {
        guard let monoBuffer, monoBuffer.frameLength > 0 else { if let label { say("❌ \(label): no audio") }; return }
        guard engine.isRunning else { say("❌ Engine not running — pick a session mode first"); return }
        let out = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: monoBuffer.frameLength)!
        out.frameLength = monoBuffer.frameLength
        let src = monoBuffer.floatChannelData![0]
        let l = out.floatChannelData![0], r = out.floatChannelData![1]
        for i in 0..<Int(out.frameLength) {
            l[i] = ear == .right ? 0 : src[i]
            r[i] = ear == .left ? 0 : src[i]
        }
        player.scheduleBuffer(out, at: nil, options: [])
        if !player.isPlaying { player.play() }
        if let label { say("▶︎ \(label) → \(ear.rawValue) ear") }
    }

    // MARK: - Record & play back (T5)

    func toggleRecording() {
        if isRecording {
            tapLock.lock(); recordFile = nil; tapLock.unlock()
            isRecording = false
            hasRecording = true
            say("■ Recording stopped")
            return
        }
        guard mode.usesMic, engine.isRunning else { say("❌ Pick a mic mode first"); return }
        do {
            let fmt = engine.inputNode.outputFormat(forBus: 0)
            let file = try AVAudioFile(forWriting: recordingURL, settings: fmt.settings)
            tapLock.lock(); recordFile = file; tapLock.unlock()
            isRecording = true
            say("● Recording from \(AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName ?? "?") at \(Int(fmt.sampleRate)) Hz")
        } catch {
            say("❌ Could not record: \(error.localizedDescription)")
        }
    }

    func playRecording(_ ear: LabEar) {
        do {
            let file = try AVAudioFile(forReading: recordingURL)
            let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: buf)
            play(Self.toMono48k(buf), ear: ear, label: "Recording (\(String(format: "%.1f", Double(file.length) / file.processingFormat.sampleRate)) s)")
        } catch {
            say("❌ Could not play recording: \(error.localizedDescription)")
        }
    }

    // MARK: - Echo / leak (T6)

    func runEchoTest() async {
        guard mode.usesMic, engine.isRunning else { say("❌ Pick a mic mode first"); return }
        say("Echo test: stay quiet… measuring 2 s of silence")
        resetPeak()
        try? await Task.sleep(for: .seconds(2))
        let quiet = readPeak()
        say("Echo test: playing tone in BOTH ears for 2 s")
        resetPeak()
        playTone(.both, seconds: 2)
        try? await Task.sleep(for: .seconds(2))
        let loud = readPeak()
        say(String(format: "Echo result: silence %.0f dB, during playback %.0f dB → leak %+.0f dB %@",
                   quiet, loud, loud - quiet, loud - quiet < 6 ? "✅ negligible" : "⚠️ mic hears the earbuds"))
    }

    private func resetPeak() { tapLock.lock(); peakDB = -120; tapLock.unlock() }
    private func readPeak() -> Float { tapLock.lock(); defer { tapLock.unlock() }; return peakDB }

    // MARK: - On-device speech recognition (T7)

    func checkSpeechSupport() async {
        say("SpeechTranscriber available on this device: \(SpeechTranscriber.isAvailable)")
        let installed = await SpeechTranscriber.installedLocales.map(\.identifier)
        for id in ["en-US", "pt-BR"] {
            let match = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id))
            say("Speech \(id): \(match.map { "supported as \($0.identifier)" } ?? "❌ NOT supported"); installed: \(installed.contains { $0.hasPrefix(id.prefix(2)) })")
        }
    }

    func startTranscribing(_ localeID: String) async {
        guard mode.usesMic, engine.isRunning else { say("❌ Pick a mic mode first"); return }
        stopTranscribing()
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            say("❌ \(localeID) not supported by SpeechTranscriber"); return
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                say("Downloading \(localeID) speech model…")
                try await request.downloadAndInstall()
                say("\(localeID) speech model installed")
            }
            guard let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                say("❌ No audio format for transcriber"); return
            }
            let micFormat = engine.inputNode.outputFormat(forBus: 0)
            let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
            tapLock.lock()
            analyzerFormat = fmt
            analyzerConverter = AVAudioConverter(from: micFormat, to: fmt)
            analyzerInput = cont
            tapLock.unlock()

            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            transcribingLocale = localeID
            transcript = ""
            try await analyzer.start(inputSequence: stream)
            say("🎙 Transcribing \(localeID) — speak now")

            Task { [weak self] in
                var finalText = ""
                var lastResult = Date()
                do {
                    for try await result in transcriber.results {
                        let text = String(result.text.characters)
                        let gap = Date().timeIntervalSince(lastResult)
                        lastResult = Date()
                        await MainActor.run {
                            guard let self else { return }
                            if result.isFinal {
                                finalText += text + " "
                                self.transcript = finalText
                                self.say(String(format: "Final (%.2fs since last update): %@", gap, text))
                            } else {
                                self.transcript = finalText + text
                            }
                        }
                    }
                } catch {
                    await MainActor.run { self?.say("❌ Transcription error: \(error.localizedDescription)") }
                }
            }
        } catch {
            say("❌ Could not start transcriber: \(error.localizedDescription)")
            stopTranscribing()
        }
    }

    func stopTranscribing() {
        tapLock.lock()
        analyzerInput?.finish()
        analyzerInput = nil
        analyzerConverter = nil
        analyzerFormat = nil
        tapLock.unlock()
        if let analyzer {
            Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
            self.analyzer = nil
        }
        if transcribingLocale != nil { say("■ Transcription stopped") }
        transcribingLocale = nil
    }

    // MARK: - Buffer helpers

    nonisolated static func toMono48k(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let target = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        guard let conv = AVAudioConverter(from: buffer.format, to: target) else { return nil }
        return convert(buffer, with: conv, to: target)
    }

    nonisolated static func convert(_ buffer: AVAudioPCMBuffer, with conv: AVAudioConverter, to target: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        conv.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }
}
