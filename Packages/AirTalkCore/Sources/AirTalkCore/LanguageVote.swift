import Foundation
import NaturalLanguage
import Speech

/// One recognized word with its audio time range and the recognizer's confidence.
public struct TimedWord: Sendable, Equatable {
    public let start: Double
    public let end: Double
    public let text: String
    public let confidence: Double?

    public init(start: Double, end: Double, text: String, confidence: Double?) {
        self.start = start; self.end = end; self.text = text; self.confidence = confidence
    }

    /// Splits a SpeechTranscriber/DictationTranscriber result into timed words
    /// (needs the `.audioTimeRange` and `.transcriptionConfidence` attribute options).
    public static func words(in text: AttributedString) -> [TimedWord] {
        text.runs.compactMap { run in
            let piece = String(text[run.range].characters)
            guard !piece.trimmingCharacters(in: .whitespaces).isEmpty,
                  let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { return nil }
            return TimedWord(start: range.start.seconds, end: range.end.seconds, text: piece,
                             confidence: run[AttributeScopes.SpeechAttributes.ConfidenceAttribute.self])
        }
    }
}

/// Decides which language an utterance was spoken in, given what each language's recognizer
/// heard over the same audio. Wrong-language recognizers write gibberish, drop words, or are less
/// confident: three independent votes, combined with weights. Works for any number of languages;
/// with two it matches the original two-way vote exactly (see LanguageVoteTests).
///
/// Validated on device (AudioLab T11): 35/36 utterances correct on EN/pt-BR stress clips.
public struct LanguageVote: Sendable {
    /// Per-language probabilities (each vote sums to 1 over the candidates it covers).
    public struct Ranking: Sendable, Equatable {
        public let probabilities: [NLLanguage: Double]
        public let confidenceVote: [NLLanguage: Double]?
        public let textVote: [NLLanguage: Double]?
        public let coverageVote: [NLLanguage: Double]?
        /// Candidates, most likely first (ties keep the later candidate first, as the two-way vote did).
        public let ranked: [NLLanguage]
        public var winner: NLLanguage? { ranked.first }
        public func probability(_ language: NLLanguage) -> Double { probabilities[language] ?? 0 }
    }

    /// The two-way result (kept so the tests can pin the vote to its original two-way behaviour).
    public struct Result: Sendable, Equatable {
        /// Probability the utterance is in the *second* language.
        public let pSecond: Double
        public let confidenceVote: Double?
        public let textVote: Double?
        public let coverageVote: Double?
        public var isSecond: Bool { pSecond >= 0.5 }
    }

    public let candidates: [NLLanguage]
    public var first: NLLanguage { candidates[0] }
    public var second: NLLanguage { candidates[candidates.count > 1 ? 1 : 0] }
    /// The text-language vote was the most reliable on device (the pt-BR model often transcribes
    /// English confidently), so it counts double.
    public var weights: (confidence: Double, text: Double, coverage: Double) = (1, 2, 1)
    /// Softmax gain for the confidence vote (a sigmoid of the gap for two languages).
    public var confidenceSlope = 12.0

    public init(candidates: [NLLanguage]) {
        precondition(!candidates.isEmpty, "LanguageVote needs at least one language")
        self.candidates = candidates
    }

    public init(first: NLLanguage, second: NLLanguage) { self.init(candidates: [first, second]) }

    public func decide(first firstWords: [TimedWord], second secondWords: [TimedWord]) -> Result {
        let r = decide([first: firstWords, second: secondWords])
        return Result(pSecond: r.probability(second), confidenceVote: r.confidenceVote?[second],
                      textVote: r.textVote?[second], coverageVote: r.coverageVote?[second])
    }

    /// `transcripts`: what each candidate language's recognizer heard (missing = heard nothing).
    public func decide(_ transcripts: [NLLanguage: [TimedWord]]) -> Ranking {
        let texts = Dictionary(uniqueKeysWithValues: candidates.map { ($0, Self.join(transcripts[$0] ?? [])) })
        let confidences = candidates.compactMap { c in Self.meanConfidence(transcripts[c] ?? []).map { (c, $0) } }

        // Confidence: softmax over the lanes that reported one. A lone confident lane whose rivals
        // heard nothing gets 0.8.
        var confVote: [NLLanguage: Double]?
        let silent = candidates.filter { texts[$0]!.isEmpty }
        if confidences.count >= 2 {
            let top = confidences.map(\.1).max()!
            let e = confidences.map { ($0.0, exp(($0.1 - top) * confidenceSlope)) }
            let sum = e.reduce(0) { $0 + $1.1 }
            confVote = Dictionary(uniqueKeysWithValues: candidates.map { c in (c, (e.first { $0.0 == c }?.1 ?? 0) / sum) })
        } else if confidences.count == 1, silent.count == candidates.count - 1, candidates.count > 1 {
            let lone = confidences[0].0
            confVote = Dictionary(uniqueKeysWithValues: candidates.map {
                ($0, $0 == lone ? 0.8 : 0.2 / Double(candidates.count - 1))
            })
        }

        // Text: each recognizer writes roughly what was said, so judge every transcript's language.
        let perText = candidates.compactMap { textProbabilities(texts[$0]!) }
        let textVote: [NLLanguage: Double]? = perText.isEmpty ? nil : Dictionary(uniqueKeysWithValues: candidates.map { c in
            (c, perText.reduce(0) { $0 + ($1[c] ?? 0) } / Double(perText.count))
        })

        // Coverage: the right recognizer transcribes the most letters.
        let letters = Dictionary(uniqueKeysWithValues: candidates.map { ($0, Double(texts[$0]!.filter(\.isLetter).count)) })
        let totalLetters = letters.values.reduce(0, +)
        let coverageVote = totalLetters >= 6 ? letters.mapValues { $0 / totalLetters } : nil

        let votes = [(confVote, weights.confidence), (textVote, weights.text), (coverageVote, weights.coverage)]
            .compactMap { v, w in v.map { ($0, w) } }
        let totalWeight = votes.reduce(0) { $0 + $1.1 }
        var p = Dictionary(uniqueKeysWithValues: candidates.map { c in
            (c, totalWeight == 0 ? 1 / Double(candidates.count)
                : votes.reduce(0) { $0 + ($1.0[c] ?? 0) * $1.1 } / totalWeight)
        })

        // Later candidates win exact ties (two-way: pSecond >= 0.5 meant "second").
        let order = { (list: [NLLanguage]) in
            list.enumerated().sorted { a, b in
                p[a.element]! != p[b.element]! ? p[a.element]! > p[b.element]! : a.offset > b.offset
            }.map(\.element)
        }
        var ranked = order(candidates)
        // Near-ties (short utterances like "Perfect, thanks!") go with the text-language vote.
        if ranked.count >= 2, let t = textVote {
            let a = ranked[0], b = ranked[1]
            if p[a]! - p[b]! < 0.1 {
                let share = p[a]! + p[b]!
                let textPicksB = t[b]! > t[a]! || (t[b]! == t[a]! && candidates.firstIndex(of: b)! > candidates.firstIndex(of: a)!)
                let (win, lose) = textPicksB ? (b, a) : (a, b)
                p[win] = share * 0.56; p[lose] = share * 0.44
                ranked = order(candidates)
            }
        }
        return Ranking(probabilities: p, confidenceVote: confVote, textVote: textVote,
                       coverageVote: coverageVote, ranked: ranked)
    }

    /// P(text is in each candidate), restricted to the candidates; nil when there's too little text.
    public func textProbabilities(_ text: String) -> [NLLanguage: Double]? {
        guard text.count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = candidates
        recognizer.processString(text)
        let h = recognizer.languageHypotheses(withMaximum: candidates.count)
        let sum = candidates.reduce(0) { $0 + (h[$1] ?? 0) }
        guard sum > 0 else { return nil }
        return Dictionary(uniqueKeysWithValues: candidates.map { ($0, (h[$0] ?? 0) / sum) })
    }

    /// P(text is in `second`) for the two-way vote.
    public func textProbabilitySecond(_ text: String) -> Double? { textProbabilities(text)?[second] }

    /// Character-weighted mean confidence.
    public static func meanConfidence(_ words: [TimedWord]) -> Double? {
        let scored = words.compactMap { w in w.confidence.map { ($0, Double(w.text.count)) } }
        let total = scored.reduce(0) { $0 + $1.1 }
        return total > 0 ? scored.reduce(0) { $0 + $1.0 * $1.1 } / total : nil
    }

    public static func join(_ words: [TimedWord]) -> String {
        words.map(\.text).joined().trimmingCharacters(in: .whitespaces)
    }
}
