import AirTalkCore
import Foundation
import Testing

struct UtteranceTests {
    func w(_ text: String, _ start: Double, _ end: Double, _ c: Double = 0.9) -> TimedWord {
        TimedWord(start: start, end: end, text: text, confidence: c)
    }

    @Test func takeKeepsTheWindowAndDropsOlderWords() {
        var lane = LaneBuffer()
        lane.add([w("old", 0, 0.5), w(" hi", 2.0, 2.4), w(" there", 2.5, 2.9), w(" next", 5, 5.4)], through: 5.4)
        let taken = lane.take(start: 2.0, end: 3.0, slack: 0.15)
        #expect(taken.map(\.text) == [" hi", " there"])
        #expect(lane.words.map(\.text) == [" next"])
    }

    @Test func caughtUpNeedsEveryLane() {
        var a = LaneBuffer(), b = LaneBuffer()
        a.add([], through: 3.0); b.add([], through: 2.5)
        #expect(!UtteranceAssembler.isCaughtUp([a, b], end: 3.0))
        b.add([], through: 2.85)
        #expect(UtteranceAssembler.isCaughtUp([a, b], end: 3.0))
    }

    @Test func decidesSpeakerTextAndAlternates() {
        let pair = LanguagePair.englishPortuguese
        let d = UtteranceAssembler.decide([
            .englishUS: [w("Oi pause", 0, 0.5, 0.3), w(" so mania", 0.5, 1, 0.3)],
            .portugueseBR: [w("Oi, posso", 0, 0.5, 0.8), w(" passar amanhã?", 0.5, 1, 0.8)],
        ], pair: pair)
        #expect(d?.speaker == .guest)
        #expect(d?.language == .portugueseBR)
        #expect(d?.text == "Oi, posso passar amanhã")
        #expect(d?.alternates == [Alternate(language: .englishUS, text: "Oi pause so mania")])
    }

    /// The English model missed "Okay"; the Portuguese one wrote it down. It's still English.
    @Test func singleWordMissedByItsOwnModel() {
        let d = UtteranceAssembler.decide([.englishUS: [], .portugueseBR: [w("Okay.", 0, 0.4, 0.66)]],
                                          pair: .englishPortuguese)
        #expect(d?.speaker == .host && d?.text == "Okay" && d?.alternates.isEmpty == true)
    }

    /// Push-to-talk: the button says who spoke, even when the vote would disagree.
    @Test func knownSpeakerOverridesTheVote() {
        let words: [Language: [TimedWord]] = [
            .englishUS: [w("So we should be good", 0, 1, 0.71)],
            .portugueseBR: [w("So we should be good", 0, 1, 0.83)],
        ]
        #expect(UtteranceAssembler.decide(words, pair: .englishPortuguese)?.speaker == .host)
        let d = UtteranceAssembler.decide(words, pair: .englishPortuguese, speaker: .guest)
        #expect(d?.speaker == .guest && d?.language == .portugueseBR)
        #expect(d?.alternates.map(\.language) == [.englishUS])
    }

    @Test func tooShortOrEmptyIsDropped() {
        let pair = LanguagePair.englishPortuguese
        #expect(UtteranceAssembler.decide([:], pair: pair) == nil)
        #expect(UtteranceAssembler.decide([.englishUS: [w("a.", 0, 0.2)]], pair: pair) == nil)
    }

    @Test func echoGuardCoversPlaybackPlusTail() {
        var guardian = EchoGuard()
        let t = Date(timeIntervalSinceReferenceDate: 100)
        #expect(!guardian.shouldIgnore(speechStartedAt: t, earbuds: false))
        guardian.playbackStarted()
        #expect(guardian.shouldIgnore(speechStartedAt: t, earbuds: false))
        #expect(!guardian.shouldIgnore(speechStartedAt: t, earbuds: true))
        guardian.playbackEnded(at: t)
        #expect(guardian.shouldIgnore(speechStartedAt: t + 0.2, earbuds: false))
        #expect(!guardian.shouldIgnore(speechStartedAt: t + 0.4, earbuds: false))
    }

    @Test func echoGuardWaitsForOverlappingPlayback() {
        var guardian = EchoGuard()
        let t = Date(timeIntervalSinceReferenceDate: 100)
        guardian.playbackStarted(); guardian.playbackStarted()
        guardian.playbackEnded(at: t)
        #expect(guardian.shouldIgnore(speechStartedAt: t + 5, earbuds: false))
    }
}

struct LanguageTagTests {
    @Test func anyTagBecomesALanguage() {
        let es = Language(bcp47: "es-MX")
        #expect(es?.nl == .spanish && es?.code == "es" && es?.speechLocale.identifier == "es_MX")
        #expect(Language(bcp47: "zh-TW")?.nl == .traditionalChinese)
        #expect(Language(bcp47: "zh-CN")?.nl == .simplifiedChinese)
        #expect(Language(bcp47: "ar-SA")?.isRightToLeft == true)
        #expect(Language(bcp47: "ja_JP")?.id == "ja-JP")
        #expect(Language(bcp47: "xx") == nil)
    }

    @Test func namesComeFromLocale() {
        #expect(Language.portugueseBR.displayName(in: Locale(identifier: "en")) == "Portuguese (Brazil)")
    }

    @Test func pairRoundTripsThroughJSON() throws {
        let pair = LanguagePair(host: .englishUS, guest: Language(bcp47: "es-ES")!)
        let data = try JSONEncoder().encode(pair)
        #expect(try JSONDecoder().decode(LanguagePair.self, from: data) == pair)
        #expect(String(decoding: data, as: UTF8.self).contains("\"es-ES\""))
    }

    @Test func sameNaturalLanguageIsInvalid() {
        #expect(!LanguagePair(host: .englishUS, guest: Language(bcp47: "en-GB")!).isValid)
        #expect(LanguagePair.englishPortuguese.isValid)
    }
}

struct CaptionApplyTests {
    @Test func engineEventsBecomeLines() {
        var store = CaptionStore()
        let id = UUID()
        store.apply(.utterance(id: id, speaker: .guest, language: .portugueseBR, text: "Oi", alternates: []))
        store.apply(.translation(id: id, text: "Hi"))
        store.apply(.status(.listening))
        #expect(store.lines.count == 1 && store.lines[0].id == id && store.lines[0].translation == "Hi")
    }
}

struct LocalizationTests {
    let available = ["en", "pt-BR", "es", "Base"]

    @Test func exactThenSameLanguage() {
        #expect(Localization.best(for: .portugueseBR, available: available) == "pt-BR")
        #expect(Localization.best(for: Language(bcp47: "pt-PT")!, available: available) == "pt-BR")
        #expect(Localization.best(for: Language(bcp47: "es-MX")!, available: available) == "es")
        #expect(Localization.best(for: .englishUS, available: available) == "en")
    }

    @Test func missingLanguageIsNil() {
        #expect(Localization.best(for: Language(bcp47: "ja-JP")!, available: available) == nil)
    }
}
