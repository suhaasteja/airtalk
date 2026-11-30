import Foundation

/// One spoken turn: what was said, in the speaker's language, and its translation.
public struct CaptionLine: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var speaker: Role
    public var original: String
    /// Other recognizers' readings of the same audio, for "Wrong language".
    public var alternates: [Alternate]
    public var translation: String
    public var originalUpdated: Date
    public var translationUpdated: Date

    public init(id: UUID = UUID(), speaker: Role, original: String = "", alternates: [Alternate] = [], translation: String = "",
                originalUpdated: Date = .distantPast, translationUpdated: Date = .distantPast) {
        self.id = id; self.speaker = speaker; self.original = original; self.alternates = alternates
        self.translation = translation; self.originalUpdated = originalUpdated; self.translationUpdated = translationUpdated
    }
}

/// The conversation's caption lines.
///
/// The engine adds one finished line per utterance and fills its translation in by id.
public struct CaptionStore: Sendable, Equatable {
    public private(set) var lines: [CaptionLine] = []

    public init() {}

    @discardableResult
    public mutating func addUtterance(id: UUID = UUID(), speaker: Role, text: String, alternates: [Alternate] = [],
                                      now: Date = Date()) -> UUID {
        lines.append(CaptionLine(id: id, speaker: speaker, original: text, alternates: alternates, originalUpdated: now))
        return id
    }

    public mutating func setTranslation(_ text: String, for id: UUID, now: Date = Date()) {
        update(id) { $0.translation = text; $0.translationUpdated = now }
    }

    public mutating func update(_ id: UUID, _ change: (inout CaptionLine) -> Void) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        change(&lines[i])
    }

    // MARK: Engine events

    /// Applies an engine's caption events (status, speaking and failures are ignored).
    public mutating func apply(_ event: EngineEvent, now: Date = Date()) {
        switch event {
        case let .utterance(id, speaker, _, text, alternates):
            addUtterance(id: id, speaker: speaker, text: text, alternates: alternates, now: now)
        case let .translation(id, text):
            setTranslation(text, for: id, now: now)
        case .status, .speaking, .failed:
            break
        }
    }

    public mutating func clear() {
        lines = []
    }
}
