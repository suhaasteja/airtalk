import AVFoundation

/// Which AirPod a sound goes to.
public enum Ear: String, CaseIterable, Sendable {
    case left, right
    public var other: Ear { self == .left ? .right : .left }
}

public enum AudioBuffers {
    /// Mean power of the first channel in dB (float buffers only).
    public static func levelDB(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -120 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        return 10 * log10(max(sum / Float(n), 1e-12))
    }

    /// Streams one buffer through a long-lived converter (keep one per stream: a fresh converter
    /// per chunk restarts the resampler and crackles).
    public static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter,
                               to target: AVAudioFormat) -> AVAudioPCMBuffer? {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }

    /// Copies a mono float buffer into one channel of a stereo buffer (the other ear stays silent).
    public static func panned(_ mono: AVAudioPCMBuffer, to ear: Ear, format stereo: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard stereo.channelCount == 2, let src = mono.floatChannelData?[0],
              let out = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: mono.frameLength) else { return nil }
        out.frameLength = mono.frameLength
        let l = out.floatChannelData![0], r = out.floatChannelData![1]
        for i in 0..<Int(out.frameLength) {
            l[i] = ear == .left ? src[i] : 0
            r[i] = ear == .right ? src[i] : 0
        }
        return out
    }
}
