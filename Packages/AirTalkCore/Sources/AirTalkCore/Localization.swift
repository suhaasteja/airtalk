import Foundation

/// Picks which of the app's localizations to show a participant, independent of the phone's language.
public enum Localization {
    /// The best available localization for `language`: exact tag, then same language
    /// (pt-PT → pt-BR), else nil (the caller falls back to English or machine-translates).
    public static func best(for language: Language, available: [String]) -> String? {
        let tags = available.filter { $0.lowercased() != "base" }
        if let exact = tags.first(where: { $0.lowercased() == language.id.lowercased() }) { return exact }
        let code = language.code.lowercased()
        let sameLanguage = tags.filter { Locale.Language(identifier: $0).languageCode?.identifier.lowercased() == code }
        // Prefer the plain language ("es") over a regional variant ("es-MX"), then the first variant.
        return sameLanguage.first(where: { !$0.contains("-") }) ?? sameLanguage.first
    }
}
