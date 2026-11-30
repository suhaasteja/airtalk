import Foundation
import NaturalLanguage

/// What one language's recognizer heard, waiting to be cut into utterances.
public struct LaneBuffer: Sendable {
    public var words: [TimedWord] = []
    /// Audio time (s) up to which this recognizer has final results.
    public var finalizedThrough = 0.0

    public init() {}

    public mutating func add(_ new: [TimedWord], through end: Double) {
        words += new
        finalizedThrough = max(finalizedThrough, end)
    }

    /// Removes and returns the words of the utterance [start, end]; drops anything older.
    public mutating func take(start: Double, end: Double, slack: Double) -> [TimedWord] {
        let inside = words.filter { w in let m = (w.start + w.end) / 2; return m >= start - slack && m <= end + slack }
        words.removeAll { $0.end <= end + slack }
        return inside
    }
}

/// Tunables for cutting and deciding utterances (seconds unless noted).
public struct UtteranceSettings: Sendable {
    /// Finalize the recognizers a little past the VAD's end of speech.
    public var finalizeSlack = 0.15
    /// A model that heard nothing in its language never catches up, so cap the wait.
    public var finalizeWait = 0.4
    /// How far behind the utterance end a lane may be and still count as caught up.
    public var lagTolerance = 0.2
    /// Words whose midpoint is this close to the utterance belong to it.
    public var wordSlack = 0.15
    /// Shorter results (in letters) are noise.
    public var minLetters = 2

    public init() {}
}

/// Another recognizer's reading of the same audio, for "Wrong language".
public struct Alternate: Hashable, Sendable {
    public let language: Language
    public let text: String
    public init(language: Language, text: String) { self.language = language; self.text = text }
}

/// The outcome for one utterance: who spoke, in which language, and what they said.
public struct UtteranceDecision: Sendable, Equatable {
    public let language: Language
    public let speaker: Role
    public let text: String
    /// Other lanes' transcripts, most likely language first (empty ones left out).
    public let alternates: [Alternate]
    public let ranking: LanguageVote.Ranking
    public var probability: Double { ranking.probability(language.nl) }
}

/// The per-utterance logic of the on-device engine, independent of Speech and audio.
public enum UtteranceAssembler {
    /// True when every lane has final results up to (nearly) the utterance end.
    public static func isCaughtUp(_ lanes: [LaneBuffer], end: Double, settings: UtteranceSettings = .init()) -> Bool {
        lanes.allSatisfy { $0.finalizedThrough >= end - settings.lagTolerance }
    }

    /// Transcript text without surrounding punctuation or space.
    public static func clean(_ words: [TimedWord]) -> String {
        LanguageVote.join(words).trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
    }

    /// Picks the language, speaker and text; nil when nothing usable was heard.
    /// `speaker` (push-to-talk) skips the vote: whoever held the button is speaking their language.
    public static func decide(_ words: [Language: [TimedWord]], pair: LanguagePair,
                              settings: UtteranceSettings = .init(), speaker known: Role? = nil) -> UtteranceDecision? {
        guard words.values.contains(where: { !$0.isEmpty }) else { return nil }
        let lanes = pair.lanes
        let ranking = pair.vote.decide(Dictionary(uniqueKeysWithValues: lanes.map { ($0.nl, words[$0] ?? []) }))
        let voted = ranking.winner.flatMap { nl in lanes.first { $0.nl == nl } }
        guard let language = known.map(pair.language(of:)) ?? voted,
              let speaker = known ?? pair.role(speaking: language) else { return nil }
        var alternates = ranking.ranked.filter { $0 != language.nl }.compactMap { nl -> Alternate? in
            guard let lane = lanes.first(where: { $0.nl == nl }) else { return nil }
            let t = clean(words[lane] ?? [])
            return t.isEmpty ? nil : Alternate(language: lane, text: t)
        }
        var text = clean(words[language] ?? [])
        // Single words ("Okay", "Sure") are often missed by their own model but written down
        // correctly by another: the vote still knows the language, so use that model's text.
        if text.filter(\.isLetter).count < settings.minLetters, !alternates.isEmpty {
            text = alternates.removeFirst().text
        }
        guard text.filter(\.isLetter).count >= settings.minLetters else { return nil }
        return UtteranceDecision(language: language, speaker: speaker, text: text,
                                 alternates: alternates, ranking: ranking)
    }
}

/// Without earbuds our own speech comes out of the phone speaker and the mic hears it.
/// Utterances that started while we were speaking (plus a short tail) are ignored.
public struct EchoGuard: Sendable {
    public var tail: TimeInterval = 0.3
    public private(set) var busyUntil = Date.distantPast
    private var playing = 0

    public init() {}

    public mutating func playbackStarted() { playing += 1; busyUntil = .distantFuture }

    public mutating func playbackEnded(at time: Date = Date()) {
        playing = max(0, playing - 1)
        if playing == 0 { busyUntil = time.addingTimeInterval(tail) }
    }

    public func shouldIgnore(speechStartedAt start: Date, earbuds: Bool) -> Bool {
        !earbuds && start < busyUntil
    }

    public mutating func reset() { playing = 0; busyUntil = .distantPast }
}
