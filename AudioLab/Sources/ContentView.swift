import SwiftUI
import Translation

struct ContentView: View {
    @EnvironmentObject var lab: AudioLab
    @StateObject private var lid = DualLID()
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var pendingText = ""

    private let samples = [
        "en": "Hi! The kitchen sink is leaking. Can someone come and fix it this week?",
        "pt": "Oi! Posso passar amanhã de manhã para ver a pia da cozinha?",
    ]

    var body: some View {
        NavigationStack {
            List {
                routeSection
                dualSection
                splitSection
                micSection
                speechSection
                translationSection
                logSection
            }
            .navigationTitle("AudioLab")
            .task {
                lid.log = { [weak lab] in lab?.say("T11 \($0)") }
                await lab.apply(lab.mode)
                if ProcessInfo.processInfo.arguments.contains("-autoT11") { startT11() }
            }
            .translationTask(translationConfig) { session in
                await runTranslation(session)
            }
        }
    }

    // MARK: Sections

    private var routeSection: some View {
        Section {
            Picker("Session", selection: Binding(get: { lab.mode }, set: { m in Task { await lab.apply(m) } })) {
                ForEach(SessionMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(lab.routeText).font(.system(.caption, design: .monospaced))
            Button("Refresh route") { lab.refreshRoute() }
        } header: {
            Text("T3 · Audio route")
        } footer: {
            Text("Expect IN = iPhone Microphone, OUT = AirPods [BluetoothA2DPOutput, 2ch] in the middle mode.")
        }
    }

    private var dualSection: some View {
        Section {
            Button(lid.starting ? "Starting…" : lid.running ? "■ Stop T11" : "▶︎ Start T11 (both transcribers live)") {
                if lid.starting { return }
                if lid.running {
                    lid.stop()
                    lab.micSink = nil
                } else {
                    startT11()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(lid.running ? .red : .green)
            Toggle("Stage 2: translate + speak into the other ear", isOn: $lid.translateAndSpeak)
            HStack {
                Text("End of speech after")
                Slider(value: $lid.endSilence, in: 0.4...1.5, step: 0.1)
                Text(String(format: "%.1f s", lid.endSilence)).font(.body.monospacedDigit())
            }
            if lid.running {
                HStack {
                    Circle().fill(lid.speaking ? Color.green : Color.gray.opacity(0.3)).frame(width: 10, height: 10)
                    Text(lid.speaking ? "speech" : "silence").font(.caption)
                    Spacer()
                    Text(lid.health).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text("EN model: \(lid.liveEN)").font(.caption).foregroundStyle(.blue).lineLimit(2)
                Text("PT model: \(lid.livePT)").font(.caption).foregroundStyle(.green).lineLimit(2)
            }
            ForEach(lid.utterances.prefix(12)) { u in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(u.language == "pt" ? "🇧🇷" : "🇺🇸").font(.title3)
                        Text(String(format: "P(pt) %.2f · %d ms", u.pPT, u.decideMs)).font(.caption.monospacedDigit())
                        Spacer()
                        Text(u.votes).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(u.sourceText).font(.body.weight(.medium))
                    if !u.translation.isEmpty {
                        Text("\(u.language == "pt" ? "🇺🇸 ← left ear" : "🇧🇷 → right ear"): \(u.translation)")
                            .font(.body).foregroundStyle(.blue)
                    }
                    if !u.timing.isEmpty { Text(u.timing).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                    Text("other model: \(u.language == "pt" ? u.enText : u.ptText)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("T11 · Local language ID (Stage 1)")
        } footer: {
            Text("Speak English or Portuguese with pauses. Each utterance should get the right flag. Leave it running ~5 min to watch thermal & battery.")
        }
    }

    private func startT11() {
        lid.speak = { [weak lab] text, language, ear, onFirstAudio in
            lab?.speak(text, language: language, ear: ear, onFirstAudio: onFirstAudio)
        }
        lid.outputIsHeadphones = { [weak lab] in lab?.outputIsHeadphones ?? false }
        Task {
            if lab.micFormat == nil { await lab.apply(.phoneMicA2DP) }
            guard let format = lab.micFormat else { lab.say("❌ T11: mic not available"); return }
            lab.stopTranscribing()
            lab.micSink = { [weak lid] buffer, db in lid?.feed(buffer, db: db) }
            // If iOS restarts the engine mid-test, the mic format can change: restart T11 on the new one.
            lab.onEngineRestart = { [weak lab, weak lid] in
                guard let lab, let lid, lid.running, let f = lab.micFormat else { return }
                Task { await lid.start(micFormat: f) }
            }
            await lid.start(micFormat: format)
        }
    }

    private var splitSection: some View {
        Section {
            HStack {
                Button("Tone LEFT") { lab.playTone(.left) }
                Spacer()
                Button("Tone RIGHT") { lab.playTone(.right) }
            }
            .buttonStyle(.borderedProminent)
            HStack {
                Button("English → LEFT") { lab.speak(samples["en"]!, language: "en-US", ear: .left) }
                Spacer()
                Button("Português → RIGHT") { lab.speak(samples["pt"]!, language: "pt-BR", ear: .right) }
            }
            .buttonStyle(.bordered)
            Button("Both at once (EN left + PT right)") {
                lab.speak(samples["en"]!, language: "en-US", ear: .left)
                lab.speak(samples["pt"]!, language: "pt-BR", ear: .right)
            }
            Button("List installed voices (T9)") { lab.listVoices() }
        } header: {
            Text("T1 · T2 · T4 · Left/right split")
        } footer: {
            Text("One bud in each ear. Left should hear a low tone, right a high tone — never both. Repeat in each session mode.")
        }
    }

    private var micSection: some View {
        Section {
            HStack {
                Text("Mic level")
                ProgressView(value: Double(max(0, min(1, (lab.micLevelDB + 80) / 80))))
                Text("\(Int(lab.micLevelDB)) dB").font(.caption.monospacedDigit()).frame(width: 60)
            }
            Button(lab.isRecording ? "■ Stop recording" : "● Record") { lab.toggleRecording() }
                .tint(lab.isRecording ? .red : .accentColor)
            if lab.hasRecording {
                HStack {
                    Button("Play LEFT") { lab.playRecording(.left) }
                    Spacer()
                    Button("Play RIGHT") { lab.playRecording(.right) }
                }
                .buttonStyle(.borderless)
            }
            Button("Run echo / leak test (T6)") { Task { await lab.runEchoTest() } }
        } header: {
            Text("T5 · T6 · T10 · Microphone")
        } footer: {
            Text("T10: while a mic mode is active, lock the phone for 30 s, unlock, and check the log keeps showing ♥ mic alive (BACKGROUND).")
        }
    }

    private var speechSection: some View {
        Section {
            Button("Check on-device speech support") { Task { await lab.checkSpeechSupport() } }
            HStack {
                Button("Transcribe EN") { Task { await lab.startTranscribing("en-US") } }
                Spacer()
                Button("Transcribe PT") { Task { await lab.startTranscribing("pt-BR") } }
                Spacer()
                Button("Stop") { lab.stopTranscribing() }.disabled(lab.transcribingLocale == nil)
            }
            .buttonStyle(.borderless)
            if !lab.transcript.isEmpty {
                Text(lab.transcript).font(.title3)
            }
        } header: {
            Text("T7 · On-device speech recognition \(lab.transcribingLocale.map { "(\($0) live)" } ?? "")")
        }
    }

    private var translationSection: some View {
        Section {
            Button("Translate EN → PT") { startTranslation(from: "en", to: "pt-BR", text: samples["en"]!) }
            Button("Translate PT → EN") { startTranslation(from: "pt-BR", to: "en", text: samples["pt"]!) }
            Button("Check language availability") { Task { await checkAvailability() } }
        } header: {
            Text("T8 · On-device translation")
        } footer: {
            Text("First run may ask to download the language — tap Download.")
        }
    }

    private var logSection: some View {
        Section {
            ForEach(Array(lab.log.prefix(200).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(.caption2, design: .monospaced))
            }
        } header: {
            HStack {
                Text("Log")
                Spacer()
                Button("Copy") { UIPasteboard.general.string = lab.log.reversed().joined(separator: "\n") }
                Button("Clear") { lab.log.removeAll() }
            }
        }
    }

    // MARK: Translation (T8)

    private func startTranslation(from: String, to: String, text: String) {
        pendingText = text
        let config = TranslationSession.Configuration(source: .init(identifier: from), target: .init(identifier: to))
        if translationConfig == config {
            translationConfig?.invalidate()
        } else {
            translationConfig = config
        }
    }

    private func runTranslation(_ session: TranslationSession) async {
        let started = Date()
        do {
            let response = try await session.translate(pendingText)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            lab.say("Translated in \(ms) ms: \(response.targetText)")
            lab.speak(response.targetText, language: response.targetLanguage.minimalIdentifier == "pt" ? "pt-BR" : "en-US",
                      ear: response.targetLanguage.minimalIdentifier == "pt" ? .right : .left)
        } catch {
            lab.say("❌ Translation failed: \(error.localizedDescription)")
        }
    }

    private func checkAvailability() async {
        let availability = LanguageAvailability()
        for (a, b) in [("en", "pt-BR"), ("pt-BR", "en")] {
            let status = await availability.status(from: .init(identifier: a), to: .init(identifier: b))
            lab.say("Translation \(a) → \(b): \(status)")
        }
    }
}
