import Foundation

/// Loudness-based speech detector that decides when an utterance starts and ends.
///
/// Feed it the level of each mic buffer; it returns `began` / `ended` events. The noise floor is
/// a low percentile of the recent levels (a plain minimum sits below fluctuating room noise, so
/// pauses never register). Speech longer than `maxUtterance` is cut so monologues and TV audio
/// still get translated in chunks.
///
/// A value type with no locking — the caller owns thread safety.
public struct EnergyVAD: Sendable {
    public struct Config: Sendable, Equatable {
        /// Silence that ends an utterance.
        public var endSilence = 0.6
        /// Longest utterance before a forced cut.
        public var maxUtterance = 7.0
        /// Shorter blips (clicks, bumps) are ignored.
        public var minSpeech = 0.25
        /// How far above the noise floor counts as speech.
        public var marginDB: Float = 9
        /// History used for the noise floor, and which percentile of it.
        public var floorWindow = 8.0
        public var floorPercentile = 0.1
        public init() {}
    }

    public enum Event: Sendable, Equatable {
        case began(at: Double)
        case ended(start: Double, end: Double, forced: Bool)
    }

    public var config: Config
    /// Seconds of audio processed so far (the timeline events refer to).
    public private(set) var time: Double = 0
    public private(set) var floorDB: Float = -60
    private var recent: [Float] = []
    private var regionStart: Double?
    private var lastLoud: Double = 0

    public init(config: Config = Config()) { self.config = config }

    public mutating func reset() {
        time = 0; floorDB = -60; recent = []; regionStart = nil; lastLoud = 0
    }

    public mutating func process(levelDB db: Float, duration: Double) -> [Event] {
        let t = time
        time += duration

        recent.append(db)
        let window = Int(config.floorWindow / max(duration, 0.005))
        if recent.count > window { recent.removeFirst(recent.count - window) }
        if recent.count >= 10 { floorDB = recent.sorted()[Int(Double(recent.count) * config.floorPercentile)] }
        let loud = db > floorDB + config.marginDB

        var events: [Event] = []
        if let s = regionStart, time - s >= config.maxUtterance {
            events.append(.ended(start: s, end: time, forced: true))
            regionStart = loud ? time : nil
            lastLoud = time
        } else if loud {
            if regionStart == nil { regionStart = t; events.append(.began(at: t)) }
            lastLoud = time
        } else if let s = regionStart, time - lastLoud >= config.endSilence {
            if lastLoud - s >= config.minSpeech { events.append(.ended(start: s, end: lastLoud, forced: false)) }
            regionStart = nil
        }
        return events
    }
}
