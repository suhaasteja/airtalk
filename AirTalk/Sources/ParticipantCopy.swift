import AirTalkCore
import SwiftUI

/// On-screen and spoken copy in one participant's language, whatever the phone's language is.
/// Strings come from Localizable.xcstrings (English source, plus the languages it covers); for any
/// other language they are machine-translated once on-device and cached (`machine`).
struct ParticipantCopy {
    let language: Language
    /// The .lproj to read from; nil means English source text.
    private let bundle: Bundle?
    /// On-device translations of `ParticipantCopy.keys` for languages the catalog lacks.
    private let machine: [String: String]

    init(_ language: Language, machine: [String: String] = [:], in main: Bundle = .main) {
        self.language = language
        self.machine = machine
        let tag = Localization.best(for: language, available: main.localizations)
        bundle = tag.flatMap { $0 == "en" ? nil : main.path(forResource: $0, ofType: "lproj").flatMap(Bundle.init(path:)) }
    }

    /// True when the catalog covers this language, or the text is English anyway.
    var isNative: Bool { bundle != nil || language.code == "en" }
    /// Keys that still need a machine translation (none when the catalog covers the language).
    var missingKeys: [String] { isNative ? [] : Self.keys.filter { machine[$0] == nil } }

    func callAsFunction(_ key: String) -> String {
        if let bundle { return bundle.localizedString(forKey: key, value: key, table: nil) }
        return machine[key] ?? key
    }

    func welcomeTitle(_ role: Role) -> String { self(role == .host ? Self.welcomeTitleHost : Self.welcomeTitleGuest) }
    func welcomeBody(_ role: Role) -> String { self(role == .host ? Self.welcomeBodyHost : Self.welcomeBodyGuest) }
    func earCheck(_ role: Role) -> String { self(role == .host ? Self.earCheckHost : Self.earCheckGuest) }

    // Keys (= English source text in the catalog).
    static let welcomeTitleHost = "Ready when you are"
    static let welcomeBodyHost = "Give them one AirPod. Tap Start, speak naturally, and pause briefly after each sentence. You'll hear their words translated in your ear."
    static let welcomeTitleGuest = "Hi! 👋"
    static let welcomeBodyGuest = "This app translates our conversation. Put one earbud in: you'll hear what I say in your language, and the text appears here. Speak normally and pause briefly after each sentence."
    static let playing = "Playing to them…"
    static let playAgain = "Play again"
    static let wrongLanguage = "Wrong language – swap"
    static let editResend = "Edit & resend"
    static let copy = "Copy"
    static let showThem = "Show them"
    static let tapToClose = "Tap to close"
    static let earCheckHost = "And this one is yours."
    static let earCheckGuest = "Hi! This earbud is yours."
    static let holdToTalk = "Hold to talk"
    static let talking = "Talking… let go when you're done"
    static let hintOwn = "Long-press to fix"
    static let hintOther = "Double-tap to hear it again, long-press to fix"

    /// Everything shown or spoken to a participant, for machine translation.
    static let keys = [welcomeTitleHost, welcomeBodyHost, welcomeTitleGuest, welcomeBodyGuest, playing, playAgain,
                       wrongLanguage, editResend, copy, showThem, tapToClose, earCheckHost, earCheckGuest,
                       hintOwn, hintOther, holdToTalk, talking]
}

extension View {
    /// Lays a view out for a participant: their locale, and right-to-left for Arabic, Hebrew…
    func participant(_ language: Language) -> some View {
        environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
    }
}

extension Role {
    /// Each person's colour, used for their pane and the "show them" card.
    var tint: Color { self == .host ? .blue : .orange }
}
