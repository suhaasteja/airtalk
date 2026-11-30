import AirTalkCore
import Foundation

// EngineEvent, SessionStatus, SessionFailure and EngineCapabilities live in AirTalkCore.

/// A way of running a two-person conversation (today only LocalEngine, fully on-device).
@MainActor
protocol TranslationEngine: AnyObject {
    var capabilities: EngineCapabilities { get }
    var onEvent: ((EngineEvent) -> Void)? { get set }
    /// Starts listening on `audio` (already running) and plays translations through `router`.
    /// Throws `SessionFailure` (or a system error) when it can't start.
    func start(pair: LanguagePair, audio: AudioIO, router: EarRouter) async throws
    func stop()
}
