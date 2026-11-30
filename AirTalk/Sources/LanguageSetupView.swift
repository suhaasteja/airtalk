import AirTalkCore
import SwiftUI
import Translation

/// Pick the two languages and download what they need. Speech models download in the app;
/// translation models through Apple's prompt (`.translationTask`); voices only in Settings.
struct LanguageSetupView: View {
    @EnvironmentObject var vm: Interpreter
    @ObservedObject var assets: LanguageAssets
    @Environment(\.dismiss) private var dismiss
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var working = false
    @State private var problem: String?
    /// Directions already prompted in this download run, so a declined prompt isn't shown again.
    @State private var asked: Set<Role> = []

    private var readiness: LanguageAssets.Readiness { assets.readiness }
    private var options: [Language] {
        var list = assets.supported
        for l in [vm.pair.host, vm.pair.guest] where !list.contains(l) { list.insert(l, at: 0) }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    picker("You speak", selection: $vm.pair.host)
                    picker("They speak", selection: $vm.pair.guest)
                    Button {
                        vm.pair = LanguagePair(host: vm.pair.guest, guest: vm.pair.host)
                    } label: { Label("Swap languages", systemImage: "arrow.up.arrow.down") }
                    if !vm.pair.isValid {
                        Label("Pick two different languages — AirTalk tells them apart by language.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("\(assets.supported.count) languages work fully offline on this iPhone.")
                }
                .disabled(vm.running || working)

                if assets.checkedPair == vm.pair { status }

                if vm.pair.isValid, assets.checkedPair == vm.pair, !readiness.isReady {
                    Section {
                        Button {
                            Task { await download() }
                        } label: {
                            HStack {
                                Label("Download what's missing", systemImage: "arrow.down.circle")
                                if working { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(working || vm.running)
                    } footer: {
                        if let problem { Text(problem).foregroundStyle(.red) }
                        else { Text("Downloads happen once. After that everything runs on the iPhone, no internet needed.") }
                    }
                }
            }
            .navigationTitle("Languages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                await assets.loadSupported()
                await vm.refreshReadiness()
            }
            .onChange(of: vm.pair) { problem = nil }
            // Apple's own download prompt for translation models; runs whenever the config changes.
            .translationTask(translationConfig) { session in
                do { try await session.prepareTranslation() }
                catch { problem = error.localizedDescription }
                await vm.refreshReadiness()
                await nextTranslationDownload()
            }
        }
    }

    private func picker(_ title: LocalizedStringKey, selection: Binding<Language>) -> some View {
        Picker(title, selection: selection) {
            ForEach(options) { language in
                Text(language.displayName(in: .current)).tag(language)
            }
        }
    }

    private var status: some View {
        Section("On this iPhone") {
            ForEach(vm.pair.lanes) { language in
                row(String(localized: "\(language.displayName(in: .current)) speech recognition"),
                    readiness.speech[language] ?? .unknown)
            }
            ForEach(Role.allCases, id: \.self) { listener in
                let from = vm.pair.language(of: listener.other), to = vm.pair.language(of: listener)
                row(String(localized: "Translation \(from.displayName(in: .current)) → \(to.displayName(in: .current))"),
                    readiness.translation[listener] ?? .unknown)
            }
            ForEach(vm.pair.lanes) { language in
                let voice = readiness.voice[language] ?? nil
                HStack {
                    Text("\(language.displayName(in: .current)) voice")
                    Spacer()
                    if let voice { Text(voice).foregroundStyle(.secondary) }
                    else { Text("Missing").foregroundStyle(.red) }
                }
            }
            if readiness.voice.values.contains(where: { $0 == nil }) {
                Text("Add a voice in Settings › Accessibility › Spoken Content › Voices. Enhanced voices sound much better.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ title: String, _ state: LanguageAssets.State) -> some View {
        HStack {
            Text(title)
            Spacer()
            switch state {
            case .installed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .downloadable: Text("Not downloaded").foregroundStyle(.secondary)
            case let .downloading(p): ProgressView(value: p).frame(width: 70)
            case .unsupported: Text("Not available").foregroundStyle(.red)
            case .unknown: ProgressView()
            }
        }
    }

    private func download() async {
        working = true
        problem = nil
        asked = []
        do {
            try await assets.installSpeech(for: vm.pair)
        } catch {
            problem = error.localizedDescription
            Log.info("assets", "speech download failed: \(error.localizedDescription)")
        }
        await vm.refreshReadiness()
        await nextTranslationDownload()
    }

    /// Asks for one missing translation direction at a time; `.translationTask` calls back here.
    private func nextTranslationDownload() async {
        guard let listener = Role.allCases.first(where: { readiness.translation[$0] == .downloadable && !asked.contains($0) }) else {
            working = false
            translationConfig = nil
            return
        }
        asked.insert(listener)
        working = true
        translationConfig = TranslationSession.Configuration(
            source: vm.pair.language(of: listener.other).translationLanguage,
            target: vm.pair.language(of: listener).translationLanguage)
    }
}
