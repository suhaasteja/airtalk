import AirTalkCore
import NaturalLanguage
import Testing

/// Fixtures are real transcripts from the stress clips (tools/stress_out, Stage 0/1 runs).
struct LanguageVoteTests {
    let vote = LanguageVote(first: .english, second: .portuguese)

    /// One word per space-separated token, spread over [0, 1] s, all with the same confidence.
    func words(_ text: String, _ confidence: Double?) -> [TimedWord] {
        let tokens = text.split(separator: " ").map(String.init)
        return tokens.enumerated().map { i, t in
            let step = 1.0 / Double(max(tokens.count, 1))
            return TimedWord(start: Double(i) * step, end: Double(i + 1) * step,
                             text: (i == 0 ? "" : " ") + t, confidence: confidence)
        }
    }

    @Test func englishSentence() {
        let r = vote.decide(first: words("Hi, the kitchen sink is leaking. Can someone come and fix it this week?", 0.98),
                            second: words("Hi, the kitch and think is leaking. someone com fix this", 0.69))
        #expect(!r.isSecond)
    }

    @Test func portugueseSentence() {
        let r = vote.decide(first: words("Ooi, por supasaramun yang, jiman yang para vera pia da cozina.", 0.32),
                            second: words("Oi, posso passar amanhã de manhã para ver a pia da cozinha?", 0.74))
        #expect(r.isSecond)
    }

    /// The English model hears one confident word; the Portuguese model hears the whole sentence.
    @Test func coverageBeatsOneConfidentWord() {
        let r = vote.decide(first: words("Monday", 0.94),
                            second: words("Pode ser segunda-feira depois do almoço.", 0.92))
        #expect(r.isSecond)
    }

    /// The pt-BR model often transcribes English confidently; the text vote must win.
    @Test func confidentPortugueseModelOnEnglish() {
        let r = vote.decide(first: words("so we should be good.", 0.71),
                            second: words("So we should be good", 0.83))
        #expect(!r.isSecond)
    }

    @Test func portugueseWithEnglishLoanwords() {
        let r = vote.decide(first: words("check in do novo in clean know a sexta essay o deadline", 0.45),
                            second: words("check-in do novo inquilino é esse é o de Adline.", 0.70))
        #expect(r.isSecond)
    }

    @Test func onlyOneModelHeardAnything() {
        #expect(!vote.decide(first: words("Thanks", 0.7), second: []).isSecond)
        #expect(vote.decide(first: [], second: words("obrigado", 0.99)).isSecond)
    }

    @Test func nothingHeardIsUndecided() {
        #expect(vote.decide(first: [], second: []).pSecond == 0.5)
    }

    @Test func meanConfidenceIsCharacterWeighted() {
        let w = [TimedWord(start: 0, end: 1, text: "aaaa", confidence: 1.0),
                 TimedWord(start: 1, end: 2, text: "b", confidence: 0.0)]
        #expect(abs(LanguageVote.meanConfidence(w)! - 0.8) < 1e-9)
    }

    /// The vote isn't tied to EN/PT.
    @Test func otherLanguagePair() {
        let es = LanguageVote(first: .english, second: .spanish)
        let r = es.decide(first: words("Kay hora ess la reunion manyana", 0.4),
                          second: words("¿Qué hora es la reunión mañana?", 0.9))
        #expect(r.isSecond)
    }
}
