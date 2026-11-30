import AirTalkCore
import Foundation
import NaturalLanguage
import Testing

/// The N-way vote must give exactly the two-way vote's answer for two languages, and work for more.
struct LanguageVoteNWayTests {
    func words(_ text: String, _ confidence: Double?) -> [TimedWord] {
        let tokens = text.split(separator: " ").map(String.init)
        return tokens.enumerated().map { i, t in
            let step = 1.0 / Double(max(tokens.count, 1))
            return TimedWord(start: Double(i) * step, end: Double(i + 1) * step,
                             text: (i == 0 ? "" : " ") + t, confidence: confidence)
        }
    }

    /// The original two-way algorithm (commit 12ff1c2), frozen as the reference.
    func legacyPSecond(first f: NLLanguage, second s: NLLanguage, _ fw: [TimedWord], _ sw: [TimedWord]) -> Double {
        let firstText = LanguageVote.join(fw), secondText = LanguageVote.join(sw)
        let firstC = LanguageVote.meanConfidence(fw), secondC = LanguageVote.meanConfidence(sw)
        var confVote: Double?
        if let a = firstC, let b = secondC { confVote = 1 / (1 + exp(-(b - a) * 12)) }
        else if firstC != nil, secondText.isEmpty { confVote = 0.2 }
        else if secondC != nil, firstText.isEmpty { confVote = 0.8 }
        func textP(_ text: String) -> Double? {
            guard text.count >= 3 else { return nil }
            let r = NLLanguageRecognizer()
            r.languageConstraints = [f, s]
            r.processString(text)
            let h = r.languageHypotheses(withMaximum: 2)
            let a = h[s] ?? 0, b = h[f] ?? 0
            return a + b > 0 ? a / (a + b) : nil
        }
        let tv = [textP(firstText), textP(secondText)].compactMap { $0 }
        let textVote = tv.isEmpty ? nil : tv.reduce(0, +) / Double(tv.count)
        let a = Double(firstText.filter(\.isLetter).count), b = Double(secondText.filter(\.isLetter).count)
        let cov: Double? = a + b >= 6 ? b / (a + b) : nil
        let weighted = [(confVote, 1.0), (textVote, 2.0), (cov, 1.0)].compactMap { v, w in v.map { ($0, w) } }
        let total = weighted.reduce(0) { $0 + $1.1 }
        var p = total == 0 ? 0.5 : weighted.reduce(0) { $0 + $1.0 * $1.1 } / total
        if abs(p - 0.5) < 0.05, let t = textVote { p = t >= 0.5 ? 0.56 : 0.44 }
        return p
    }

    static let fixtures: [(String, Double?, String, Double?)] = [
        ("Hi, the kitchen sink is leaking. Can someone come and fix it this week?", 0.98,
         "Hi, the kitch and think is leaking. someone com fix this", 0.69),
        ("Ooi, por supasaramun yang, jiman yang para vera pia da cozina.", 0.32,
         "Oi, posso passar amanhã de manhã para ver a pia da cozinha?", 0.74),
        ("Monday", 0.94, "Pode ser segunda-feira depois do almoço.", 0.92),
        ("so we should be good.", 0.71, "So we should be good", 0.83),
        ("check in do novo in clean know a sexta essay o deadline", 0.45,
         "check-in do novo inquilino é esse é o de Adline.", 0.70),
        ("Thanks", 0.7, "", nil), ("", nil, "obrigado", 0.99), ("", nil, "", nil),
        ("Perfect, thanks!", 0.80, "Perfeito tanks", 0.79), ("OK", 0.9, "Ok", 0.9),
        ("yes", nil, "sim", 0.6), ("the rent", 0.7, "o aluguel", nil),
    ]

    @Test(arguments: 0..<fixtures.count)
    func twoWayMatchesLegacy(_ i: Int) {
        let (a, ca, b, cb) = Self.fixtures[i]
        let fw = words(a, ca), sw = words(b, cb)
        for (f, s) in [(NLLanguage.english, NLLanguage.portuguese), (.portuguese, .english)] {
            let new = LanguageVote(first: f, second: s).decide(first: fw, second: sw).pSecond
            #expect(abs(new - legacyPSecond(first: f, second: s, fw, sw)) < 1e-9)
        }
    }

    @Test func threeLanguages() {
        let vote = LanguageVote(candidates: [.english, .portuguese, .spanish])
        let r = vote.decide([
            .english: words("Kay or a s la reunion mania", 0.40),
            .portuguese: words("Que hora é a reunião manhã", 0.55),
            .spanish: words("¿Qué hora es la reunión mañana?", 0.90),
        ])
        #expect(r.winner == .spanish)
        #expect(abs(r.probabilities.values.reduce(0, +) - 1) < 1e-9)
    }

    @Test func missingLanesCountAsSilence() {
        let r = LanguageVote(candidates: [.english, .portuguese, .french]).decide([.french: words("merci beaucoup", 0.9)])
        #expect(r.winner == .french)
    }

    @Test func singleLanguage() {
        let r = LanguageVote(candidates: [.english]).decide([.english: words("hello there", 0.9)])
        #expect(r.winner == .english && r.probability(.english) == 1)
    }
}
