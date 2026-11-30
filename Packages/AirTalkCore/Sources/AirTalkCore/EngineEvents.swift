import Foundation

/// What a session is doing, for the status line. The UI words it in the host's language.
public enum SessionStatus: Sendable, Equatable {
    case idle
    case preparing
    case downloading(Language)
    /// Listening for speech; each sentence is translated after a short pause.
    case listening
    /// Push-to-talk: listening only while someone holds their button.
    case holdToTalk
    case checkingEars
    case stopped
    case failed(SessionFailure)
}

/// Why a session couldn't start or stopped on its own.
public enum SessionFailure: Error, Sendable, Equatable {
    case micPermissionDenied
    case micNotRunning
    case noAudioFormat(Language)
    case speechUnavailable(Language)
    case translationUnavailable(from: Language, to: Language)
    /// Text from the system, shown as is.
    case other(String)
}

/// What an engine reports while a conversation runs. The coordinator turns these into captions,
/// status and playback; engines never touch the UI.
public enum EngineEvent: Sendable, Equatable {
    case status(SessionStatus)
    case speaking(Bool)
    /// A whole utterance, decided and cleaned up.
    case utterance(id: UUID, speaker: Role, language: Language, text: String, alternates: [Alternate])
    /// The translation of an earlier utterance.
    case translation(id: UUID, text: String)
    /// The engine stopped on its own (mic lost, models missing…).
    case failed(SessionFailure)
}

/// What the UI may offer for a line produced by an engine.
public struct EngineCapabilities: Sendable, Equatable {
    /// "Wrong language – swap" needs the other recognizers' transcripts.
    public var canSwapLanguage: Bool
    /// Hold-to-talk buttons decide who speaks.
    public var canPushToTalk: Bool
    public init(canSwapLanguage: Bool, canPushToTalk: Bool) {
        self.canSwapLanguage = canSwapLanguage; self.canPushToTalk = canPushToTalk
    }
}
