import AirTalkCore
import Translation

/// Apple's on-device translation for a language pair, one cached session per direction.
/// Used by LocalEngine and by the fix actions (edit & resend, wrong-language swap) in any mode.
@MainActor
final class OnDeviceTranslator {
    private var sessions: [Role: TranslationSession] = [:]
    private var pair: LanguagePair?

    /// Translates the other person's words into `listener`'s language.
    func translate(_ text: String, for listener: Role, pair: LanguagePair) async throws -> String {
        try await session(for: listener, pair: pair).translate(text).targetText
    }

    /// Loads the models and runs a throwaway translation so the first real one isn't ~0.7 s slower.
    func warmUp(pair: LanguagePair) async {
        for listener in [Role.guest, .host] {
            let session = session(for: listener, pair: pair)
            try? await session.prepareTranslation()
            _ = try? await session.translate("OK")
        }
    }

    private func session(for listener: Role, pair: LanguagePair) -> TranslationSession {
        if self.pair != pair { sessions = [:]; self.pair = pair }
        if let s = sessions[listener] { return s }
        let s = TranslationSession(installedSource: pair.language(of: listener.other).translationLanguage,
                                   target: pair.language(of: listener).translationLanguage)
        sessions[listener] = s
        return s
    }
}
