import AirTalkCore
import AVFoundation
import Speech
import Translation

/// Which on-device models a language pair needs, whether they're installed, and downloading them.
/// Speech models download here; translation models download through Apple's own prompt
/// (`.translationTask`, see LanguageSetupView), which only a SwiftUI view can show.
@MainActor
final class LanguageAssets: ObservableObject {
    enum State: Equatable { case installed, downloadable, downloading(Double), unsupported, unknown }

    struct Readiness: Equatable {
        var speech: [Language: State] = [:]
        /// Keyed by listener: the model translating the other person's words into theirs.
        var translation: [Role: State] = [:]
        /// Name of the voice each language would use (nil = none installed).
        var voice: [Language: String?] = [:]
        var isReady: Bool {
            !speech.isEmpty && speech.values.allSatisfy { $0 == .installed }
                && translation.values.allSatisfy { $0 == .installed } && voice.values.allSatisfy { $0 != nil }
        }
    }

    /// Languages Apple can both transcribe and translate on this device, by name.
    @Published private(set) var supported: [Language] = []
    @Published private(set) var readiness = Readiness()
    @Published private(set) var checkedPair: LanguagePair?

    private let availability = LanguageAvailability()

    func loadSupported() async {
        guard supported.isEmpty else { return }
        let speech = await SpeechTranscriber.supportedLocales
        let translatable = Set(await availability.supportedLanguages.compactMap { $0.languageCode?.identifier })
        var seen = Set<String>()
        supported = speech.compactMap { locale -> Language? in
            guard let language = Language(bcp47: locale.identifier(.bcp47)), translatable.contains(language.code),
                  seen.insert(language.id).inserted else { return nil }
            return language
        }
        .sorted { $0.displayName(in: .current).localizedCompare($1.displayName(in: .current)) == .orderedAscending }
        Log.info("assets", "\(supported.count) languages available on-device")
    }

    @discardableResult
    func check(_ pair: LanguagePair) async -> Readiness {
        var r = Readiness()
        for language in pair.lanes {
            r.speech[language] = await speechState(language)
            r.voice[language] = AudioIO.bestVoice(for: language.voiceLanguage)?.name
        }
        for listener in Role.allCases {
            let from = pair.language(of: listener.other), to = pair.language(of: listener)
            r.translation[listener] = switch await availability.status(from: from.translationLanguage, to: to.translationLanguage) {
            case .installed: .installed
            case .supported: .downloadable
            case .unsupported: .unsupported
            @unknown default: .unknown
            }
        }
        readiness = r
        checkedPair = pair
        return r
    }

    private func speechState(_ language: Language) async -> State {
        switch await AssetInventory.status(forModules: [Self.transcriber(language)]) {
        case .installed: .installed
        case .supported: .downloadable
        case .downloading: .downloading(0)
        case .unsupported: .unsupported
        @unknown default: .unknown
        }
    }

    /// Downloads the pair's missing speech models, reporting progress in `readiness`.
    func installSpeech(for pair: LanguagePair) async throws {
        try await reserve(pair.lanes)
        for language in pair.lanes where readiness.speech[language] != .installed {
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: [Self.transcriber(language)]) else {
                readiness.speech[language] = .installed
                continue
            }
            Log.info("assets", "downloading \(language.id) speech model")
            let progress = request.progress
            let poll = Task { [weak self] in
                while !Task.isCancelled {
                    self?.readiness.speech[language] = .downloading(progress.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            defer { poll.cancel() }
            try await request.downloadAndInstall()
            readiness.speech[language] = .installed
        }
    }

    /// iOS keeps a limited number of speech languages reserved per app; release ones we no longer use.
    private func reserve(_ languages: [Language]) async throws {
        let wanted = Set(languages.map { $0.speechLocale.identifier(.bcp47) })
        let reserved = await AssetInventory.reservedLocales
        let spare = reserved.filter { !wanted.contains($0.identifier(.bcp47)) }
        var free = AssetInventory.maximumReservedLocales - reserved.count
        for locale in spare where free < languages.count {
            await AssetInventory.release(reservedLocale: locale)
            Log.info("assets", "released speech language \(locale.identifier)")
            free += 1
        }
        for language in languages where !reserved.contains(where: { $0.identifier(.bcp47) == language.speechLocale.identifier(.bcp47) }) {
            try await AssetInventory.reserve(locale: language.speechLocale)
        }
    }

    static func transcriber(_ language: Language) -> SpeechTranscriber {
        SpeechTranscriber(locale: language.speechLocale, transcriptionOptions: [], reportingOptions: [.volatileResults],
                          attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    }
}
