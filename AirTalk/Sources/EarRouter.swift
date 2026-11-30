import AirTalkCore
import Foundation

/// Decides which ear each person's translation goes to and speaks it there with an on-device
/// voice. Also reports who is currently hearing speech, for the "Playing to them…" cue.
@MainActor
final class EarRouter {
    private let audio: AudioIO
    var hostEar: Ear = .left
    /// Called with the listener when sound starts, and nil when it has finished.
    var onPlaying: ((Role?) -> Void)?
    private var playingCount = 0

    init(audio: AudioIO) { self.audio = audio }

    func ear(of role: Role) -> Ear { role == .host ? hostEar : hostEar.other }

    /// Speaks `text` with an on-device voice into `listener`'s ear. `onFinished` always fires,
    /// once playback ends or at once when the language has no voice.
    @discardableResult
    func speak(_ text: String, language: Language, to listener: Role,
               onFirstAudio: @escaping () -> Void = {}, onFinished: @escaping () -> Void = {}) -> Bool {
        var started = false
        return audio.speak(text, language: language.voiceLanguage, to: ear(of: listener), onFirstAudio: { [weak self] in
            started = true
            onFirstAudio()
            guard let self else { return }
            self.playingCount += 1
            self.onPlaying?(listener)
        }, onFinished: { [weak self] in
            onFinished()
            guard let self, started else { return }
            self.playingCount = max(0, self.playingCount - 1)
            if self.playingCount == 0 { self.onPlaying?(nil) }
        })
    }

    /// Speaks and waits until it has been heard.
    func speakAndWait(_ text: String, language: Language, to listener: Role) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            speak(text, language: language, to: listener, onFinished: { done.resume() })
        }
    }

    func chime(to listener: Role) { audio.chime(to: ear(of: listener)) }
}
