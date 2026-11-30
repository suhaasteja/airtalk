import Foundation
import NaturalLanguage

/// Everything the pipeline needs to know about one spoken language. Built from a BCP-47 tag,
/// so any language Apple's on-device models support can be used; names come from `Locale`.
public struct Language: Hashable, Sendable, Identifiable, Codable {
    /// BCP-47 tag, e.g. "en-US", "pt-BR".
    public let id: String
    /// Language for NLLanguageRecognizer (the text vote).
    public let nl: NLLanguage

    /// Nil when the tag has no language code or NaturalLanguage can't recognize it (the vote needs it).
    public init?(bcp47 tag: String) {
        let id = tag.replacingOccurrences(of: "_", with: "-")
        guard let nl = Self.nlLanguage(for: Locale.Language(identifier: id)) else { return nil }
        self.id = id; self.nl = nl
    }

    public init(from decoder: Decoder) throws {
        let tag = try decoder.singleValueContainer().decode(String.self)
        guard let language = Language(bcp47: tag) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown language \(tag)"))
        }
        self = language
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }

    public var locale: Locale { Locale(identifier: id) }
    /// Locale for SpeechTranscriber / DictationTranscriber.
    public var speechLocale: Locale { Locale(identifier: id.replacingOccurrences(of: "-", with: "_")) }
    /// Language for the Translation framework.
    public var translationLanguage: Locale.Language { Locale.Language(identifier: id) }
    /// Voice language for AVSpeechSynthesizer.
    public var voiceLanguage: String { id }
    /// Base language code, e.g. "pt" (String Catalog fallback).
    public var code: String { Locale.Language(identifier: id).languageCode?.identifier ?? id }
    /// Right-to-left scripts (Arabic, Hebrew…) mirror the layout.
    public var isRightToLeft: Bool { Locale.Language(identifier: id).characterDirection == .rightToLeft }

    /// The name as written in `locale`, e.g. "Portuguese (Brazil)" in English.
    public func displayName(in locale: Locale) -> String {
        locale.localizedString(forIdentifier: id) ?? id
    }
    /// The name in the language itself, e.g. "português (Brasil)".
    public var nativeName: String { displayName(in: locale) }

    /// Maps a locale's language to NaturalLanguage's, including Chinese script variants.
    static func nlLanguage(for language: Locale.Language) -> NLLanguage? {
        guard let code = language.languageCode?.identifier else { return nil }
        var raw = code
        if code == "zh" {
            let script = language.script?.identifier
                ?? (["TW", "HK", "MO"].contains(language.region?.identifier ?? "") ? "Hant" : "Hans")
            raw = "zh-\(script)"
        }
        if code == "nb" || code == "nn" || code == "no" { raw = "nb" }
        let nl = NLLanguage(raw)
        return knownNL.contains(nl) ? nl : nil
    }

    /// Languages NLLanguageRecognizer can tell apart.
    static let knownNL: Set<NLLanguage> = [
        .amharic, .arabic, .armenian, .bengali, .bulgarian, .burmese, .catalan, .cherokee, .croatian, .czech,
        .danish, .dutch, .english, .finnish, .french, .georgian, .german, .greek, .gujarati, .hebrew, .hindi,
        .hungarian, .icelandic, .indonesian, .italian, .japanese, .kannada, .khmer, .korean, .lao, .malay,
        .malayalam, .marathi, .mongolian, .norwegian, .oriya, .persian, .polish, .portuguese, .punjabi,
        .romanian, .russian, .simplifiedChinese, .sinhalese, .slovak, .spanish, .swedish, .tamil, .telugu,
        .thai, .tibetan, .traditionalChinese, .turkish, .ukrainian, .urdu, .vietnamese, .kazakh,
    ]
}

public extension Language {
    static let englishUS = Language(bcp47: "en-US")!
    static let portugueseBR = Language(bcp47: "pt-BR")!
}

/// The two people in the conversation. The host owns the phone; the guest is handed an AirPod.
public enum Role: String, Sendable, CaseIterable, Codable {
    case host, guest
    public var other: Role { self == .host ? .guest : .host }
}

/// Who speaks what: the host's language and the guest's.
public struct LanguagePair: Hashable, Sendable, Codable {
    public var host: Language
    public var guest: Language

    public init(host: Language, guest: Language) { self.host = host; self.guest = guest }

    public static let englishPortuguese = LanguagePair(host: .englishUS, guest: .portugueseBR)

    public func language(of role: Role) -> Language { role == .host ? host : guest }
    /// The role whose language this is (nil if neither).
    public func role(speaking language: Language) -> Role? {
        language == host ? .host : language == guest ? .guest : nil
    }
    /// One recognizer lane per language, host first.
    public var lanes: [Language] { host == guest ? [host] : [host, guest] }
    /// The vote can only separate languages NaturalLanguage tells apart (not en-US vs en-GB).
    public var isValid: Bool { host.nl != guest.nl }
    /// The language vote over this pair's lanes.
    public var vote: LanguageVote { LanguageVote(candidates: lanes.map(\.nl)) }
}
