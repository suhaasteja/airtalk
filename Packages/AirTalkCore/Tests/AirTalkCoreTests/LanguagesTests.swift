import AirTalkCore
import Testing

struct LanguagesTests {
    @Test func presetCodes() {
        let pair = LanguagePair.englishPortuguese
        #expect(pair.host.speechLocale.identifier == "en_US")
        #expect(pair.guest.speechLocale.identifier == "pt_BR")
        #expect(pair.guest.voiceLanguage == "pt-BR")
        #expect(pair.guest.code == "pt")
    }

    @Test func roles() {
        let pair = LanguagePair.englishPortuguese
        #expect(pair.role(speaking: .portugueseBR) == .guest)
        #expect(pair.language(of: .host) == .englishUS)
        #expect(Role.host.other == .guest)
    }
}
