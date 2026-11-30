import AirTalkCore
import AVFoundation
import Testing

struct EnergyVADTests {
    let frame = 0.02

    /// Feeds `seconds` of a constant level (optionally with ±jitter dB) and collects events.
    func feed(_ vad: inout EnergyVAD, _ db: Float, _ seconds: Double, jitter: Float = 0) -> [EnergyVAD.Event] {
        var events: [EnergyVAD.Event] = []
        for i in 0..<Int(seconds / frame) {
            let wobble = jitter == 0 ? 0 : (i % 2 == 0 ? jitter : -jitter)
            events += vad.process(levelDB: db + wobble, duration: frame)
        }
        return events
    }

    @Test func oneUtteranceBetweenSilences() {
        var vad = EnergyVAD()
        var events = feed(&vad, -60, 1)
        events += feed(&vad, -25, 1.5)
        events += feed(&vad, -60, 1)
        #expect(events.count == 2)
        guard case let .ended(start, end, forced) = events.last else { Issue.record("no end"); return }
        #expect(abs(start - 1.0) < 0.05)
        #expect(abs(end - 2.5) < 0.05)
        #expect(!forced)
    }

    @Test func shortClickIsIgnored() {
        var vad = EnergyVAD()
        var events = feed(&vad, -60, 1)
        events += feed(&vad, -20, 0.1)
        events += feed(&vad, -60, 1)
        #expect(!events.contains { if case .ended = $0 { true } else { false } })
    }

    @Test func pauseShorterThanEndSilenceKeepsOneUtterance() {
        var vad = EnergyVAD()
        var events = feed(&vad, -60, 1)
        events += feed(&vad, -25, 1)
        events += feed(&vad, -60, 0.4)     // thinking pause < 0.6 s
        events += feed(&vad, -25, 1)
        events += feed(&vad, -60, 1)
        #expect(events.filter { if case .ended = $0 { true } else { false } }.count == 1)
    }

    @Test func longSpeechIsCutAtMaxUtterance() {
        var vad = EnergyVAD()
        var events = feed(&vad, -60, 1)
        events += feed(&vad, -25, 10)
        #expect(events.contains { if case .ended(_, _, true) = $0 { true } else { false } })
    }

    /// Regression: with a plain-minimum floor, fluctuating room noise hid the pauses
    /// (whole clips merged into 7 s blocks on device).
    @Test func pausesStillFoundInFluctuatingNoise() {
        var vad = EnergyVAD()
        var events = feed(&vad, -45, 2, jitter: 4)
        for _ in 0..<3 {
            events += feed(&vad, -22, 1.5, jitter: 3)
            events += feed(&vad, -45, 1.2, jitter: 4)
        }
        #expect(events.filter { if case .ended(_, _, false) = $0 { true } else { false } }.count == 3)
    }

    @Test func pannedBufferIsSilentInTheOtherEar() throws {
        let mono = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let stereo = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buf = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 4)!
        buf.frameLength = 4
        for i in 0..<4 { buf.floatChannelData![0][i] = 0.5 }
        let out = try #require(AudioBuffers.panned(buf, to: .right, format: stereo))
        #expect((0..<4).allSatisfy { out.floatChannelData![0][$0] == 0 && out.floatChannelData![1][$0] == 0.5 })
    }
}
