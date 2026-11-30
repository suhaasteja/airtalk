// Offline check of the local pipeline: run one SpeechTranscriber per language side by side on
// recorded clips, cut utterances with the app's VAD and UtteranceAssembler (the exact code that
// ships), decide each utterance's language, and score it against truth.json.
//
// Build & run: tools/local_lid/run.sh [scenario ...]
// Any pair: HOST=es-ES GUEST=en-US tools/local_lid/run.sh … (truth.json "lang" = language code, e.g. "es").

import AirTalkCore
import AVFoundation
import Foundation
import NaturalLanguage
import Speech

typealias Final = TimedWord

struct TruthLine: Decodable {
    let id: String, speaker: String, lang: String, text: String, on: Double, off: Double
}
struct Truth: Decodable { let lines: [TruthLine] }

/// TRANSCRIBER=dictation switches to DictationTranscriber (short-form + far-field hints) for comparison.
let useDictation = ProcessInfo.processInfo.environment["TRANSCRIBER"] == "dictation"


func transcribeDictation(_ url: URL, locale: Locale) async throws -> (finals: [Final], seconds: Double) {
    let transcriber = DictationTranscriber(locale: locale, contentHints: [.shortForm, .farField],
                                           transcriptionOptions: [.punctuation], reportingOptions: [.frequentFinalization],
                                           attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await request.downloadAndInstall()
    }
    let file = try AVAudioFile(forReading: url)
    let started = Date()
    let collector = Task { () -> [Final] in
        var out: [Final] = []
        for try await result in transcriber.results where result.isFinal { out += TimedWord.words(in: result.text) }
        return out.sorted { $0.start < $1.start }
    }
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    if let last = try await analyzer.analyzeSequence(from: file) {
        try await analyzer.finalizeAndFinish(through: last)
    } else {
        await analyzer.cancelAndFinishNow()
    }
    return (try await collector.value, Date().timeIntervalSince(started))
}

func transcribe(_ url: URL, locale: Locale) async throws -> (finals: [Final], seconds: Double) {
    if useDictation { return try await transcribeDictation(url, locale: locale) }
    let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                        attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        FileHandle.standardError.write("Downloading \(locale.identifier) model…\n".data(using: .utf8)!)
        try await request.downloadAndInstall()
    }
    let file = try AVAudioFile(forReading: url)
    let started = Date()
    // Collect word-level runs (text, time range, confidence), then split on pauses ourselves:
    // file-mode finals can span a whole conversation, so they are not usable as utterances.
    let collector = Task { () -> [Final] in
        var words: [Final] = []
        for try await result in transcriber.results where result.isFinal {
            for run in result.text.runs {
                let piece = String(result.text[run.range].characters)
                guard !piece.trimmingCharacters(in: .whitespaces).isEmpty,
                      let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { continue }
                words.append(Final(start: range.start.seconds, end: range.end.seconds, text: piece,
                                   confidence: run[AttributeScopes.SpeechAttributes.ConfidenceAttribute.self]))
            }
        }
        return words.sorted { $0.start < $1.start }
    }
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    if let last = try await analyzer.analyzeSequence(from: file) {
        try await analyzer.finalizeAndFinish(through: last)
    } else {
        await analyzer.cancelAndFinishNow()
    }
    let finals = try await collector.value
    return (finals, Date().timeIntervalSince(started))
}


/// Speech regions from the audio itself, using the app's detector (AirTalkCore.EnergyVAD).
func speechRegions(_ url: URL) throws -> [(Double, Double)] {
    let file = try AVAudioFile(forReading: url)
    let fmt = file.processingFormat
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    let x = buf.floatChannelData![0], n = Int(buf.frameLength), hop = Int(fmt.sampleRate * 0.02)
    var vad = EnergyVAD()
    var regions: [(Double, Double)] = []
    for i in stride(from: 0, to: n - hop, by: hop) {
        var e: Float = 0
        for j in i..<(i + hop) { e += x[j] * x[j] }
        let db = 10 * log10(max(e / Float(hop), 1e-10))
        for case let .ended(s, end, _) in vad.process(levelDB: db, duration: 0.02) { regions.append((s, end)) }
    }
    return regions
}


let pair = LanguagePair(host: Language(bcp47: ProcessInfo.processInfo.environment["HOST"] ?? "en-US")!,
                        guest: Language(bcp47: ProcessInfo.processInfo.environment["GUEST"] ?? "pt-BR")!)

struct Utterance {
    var start: Double, end: Double
    var words: [Language: [Final]]
    var decision: UtteranceDecision?
}

/// Cuts each lane's words into the VAD regions exactly as LocalEngine does (LaneBuffer.take), then decides.
func utterances(_ finals: [Language: [Final]], regions: [(Double, Double)]) -> [Utterance] {
    var settings = UtteranceSettings()
    if let slack = ProcessInfo.processInfo.environment["WORD_SLACK"].flatMap(Double.init) { settings.wordSlack = slack }
    var lanes = finals.mapValues { words -> LaneBuffer in var b = LaneBuffer(); b.add(words, through: .infinity); return b }
    return regions.compactMap { start, end in
        var words: [Language: [Final]] = [:]
        for language in pair.lanes { words[language] = lanes[language]?.take(start: start, end: end, slack: settings.wordSlack) ?? [] }
        guard words.values.contains(where: { !$0.isEmpty }) else { return nil }
        return Utterance(start: start, end: end, words: words,
                         decision: UtteranceAssembler.decide(words, pair: pair, settings: settings))
    }
}

/// Which language each single vote would have picked.
func label(_ vote: [NLLanguage: Double]?) -> String? {
    guard let vote, let best = vote.max(by: { $0.value < $1.value })?.key else { return nil }
    return pair.lanes.first { $0.nl == best }?.code
}

func truthFor(_ u: Utterance, _ lines: [TruthLine]) -> TruthLine? {
    let scored = lines.map { l in (l, max(0, min(u.end, l.off) - max(u.start, l.on))) }
    guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0.2 else { return nil }
    return best.0
}

@main
struct LocalLID {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        print("Pair: \(pair.host.id) (host) ↔ \(pair.guest.id) (guest)")
        let scenarios = Array(CommandLine.arguments.dropFirst(2))
        var totals = (n: 0, conf: 0, text: 0, comb: 0, audio: 0.0, wall: 0.0)
        var report: [[String: Any]] = []

        for name in scenarios {
            let dir = root.appendingPathComponent(name)
            let wav = dir.appendingPathComponent("input.wav")
            let truth = try JSONDecoder().decode(Truth.self, from: Data(contentsOf: dir.appendingPathComponent("truth.json")))
            let audioSeconds = try { let f = try AVAudioFile(forReading: wav); return Double(f.length) / f.fileFormat.sampleRate }()

            var finals: [Language: [Final]] = [:]
            var wall = 0.0
            try await withThrowingTaskGroup(of: (Language, [Final], Double).self) { group in
                for language in pair.lanes {
                    group.addTask { let r = try await transcribe(wav, locale: language.speechLocale); return (language, r.finals, r.seconds) }
                }
                for try await (language, words, seconds) in group { finals[language] = words; wall = max(wall, seconds) }
            }
            totals.audio += audioSeconds; totals.wall += wall

            print("\n=== \(name)  (\(String(format: "%.0f", audioSeconds)) s audio, \(pair.lanes.count) transcribers in parallel took \(String(format: "%.1f", wall)) s) ===")
            var n = 0, okConf = 0, okText = 0, okComb = 0
            for u in utterances(finals, regions: try speechRegions(wav)) {
                let combined = u.decision?.language.code ?? "—"
                let t = truthFor(u, truth.lines)
                let r = u.decision?.ranking
                let byConf = label(r?.confidenceVote), byText = label(r?.textVote)
                let mark = t.map { combined == $0.lang ? "✅" : "❌" } ?? "·"
                if let t {
                    n += 1
                    if byConf == t.lang { okConf += 1 }
                    if byText == t.lang { okText += 1 }
                    if combined == t.lang { okComb += 1 }
                }
                print(String(format: "%@ %5.1f–%5.1fs  truth=%@ → %@ (P=%.2f  conf:%@ text:%@)",
                             mark, u.start, u.end, t?.lang ?? "—", combined, u.decision?.probability ?? 0,
                             byConf ?? "–", byText ?? "–"))
                var texts: [String: String] = [:]
                for language in pair.lanes {
                    let words = u.words[language] ?? []
                    let text = LanguageVote.join(words)
                    texts[language.code] = text
                    print("     \(language.id) model: \(text.isEmpty ? "∅" : text)  [\(LanguageVote.meanConfidence(words).map { String(format: "%.2f", $0) } ?? "–")]")
                }
                if let t { print("     truth   : \(t.text)") }
                report.append(["scenario": name, "start": u.start, "end": u.end, "truth": t?.lang ?? NSNull(),
                               "combined": combined, "p": u.decision?.probability ?? 0, "transcripts": texts])
            }
            print("  → language correct: combined \(okComb)/\(n), confidence-only \(okConf)/\(n), text-only \(okText)/\(n)")
            totals.n += n; totals.conf += okConf; totals.text += okText; totals.comb += okComb
        }

        print(String(format: "\nTOTAL utterances %d · combined %d (%.0f%%) · confidence-only %d · text-only %d",
                     totals.n, totals.comb, 100 * Double(totals.comb) / Double(max(totals.n, 1)), totals.conf, totals.text))
        print(String(format: "Speed: %.0f s of audio in %.0f s wall (%.1f× real time, %d transcribers at once)",
                     totals.audio, totals.wall, totals.audio / max(totals.wall, 0.001), pair.lanes.count))
        let out = root.appendingPathComponent("local_lid.json")
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]).write(to: out)
        print("Saved \(out.path)")
    }
}
