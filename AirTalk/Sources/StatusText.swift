import AirTalkCore
import Foundation

/// Status and error wording for the host's controls (the phone's language, via the String Catalog).
extension SessionStatus {
    var text: String {
        switch self {
        case .idle: String(localized: "Ready")
        case .preparing: String(localized: "Getting ready…")
        case let .downloading(language): String(localized: "Downloading \(language.displayName(in: .current))…")
        case .listening: String(localized: "Listening — take turns, pause after each sentence")
        case .holdToTalk: String(localized: "Listening — hold your button while you talk")
        case .checkingEars: String(localized: "Ear check…")
        case .stopped: String(localized: "Stopped")
        case let .failed(failure): "❌ " + failure.text
        }
    }
}

extension SessionFailure {
    var text: String {
        let name = { (l: Language) in l.displayName(in: .current) }
        return switch self {
        case .micPermissionDenied: String(localized: "Microphone permission denied (Settings › AirTalk)")
        case .micNotRunning: String(localized: "The microphone isn't running")
        case let .noAudioFormat(l): String(localized: "No audio format for \(name(l))")
        case let .speechUnavailable(l): String(localized: "\(name(l)) speech recognition isn't available on this iPhone")
        case let .translationUnavailable(from, to): String(localized: "Translation \(name(from)) → \(name(to)) isn't downloaded")
        case let .other(message): message
        }
    }
}

extension SessionFailure: @retroactive LocalizedError {
    public var errorDescription: String? { text }
}
