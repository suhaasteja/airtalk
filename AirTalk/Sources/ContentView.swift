import AirTalkCore
import SwiftUI

@main
struct AirTalkApp: App {
    @StateObject private var interpreter = Interpreter()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(interpreter)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .task {
                    #if DEBUG
                    // Used by tools/app_local_test.py to start a session unattended (debug builds only).
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-pttScript") { interpreter.pushToTalk = true }
                    if args.contains("-autoStart") { await interpreter.start() }
                    // Used by tools/app_local_test.py --ptt: "host@0.0-5.3,guest@6.8-11.9" (seconds from now).
                    if let i = args.firstIndex(of: "-pttScript"), i + 1 < args.count {
                        await interpreter.runPushToTalkScript(args[i + 1])
                    }
                    #endif
                }
        }
    }
}

enum LayoutMode: String, CaseIterable, Identifiable {
    case auto, table, hand
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: String(localized: "Automatic")
        case .table: String(localized: "Phone on table")
        case .hand: String(localized: "Phone in hand")
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var vm: Interpreter
    @StateObject private var pose = PhonePose()
    @State private var layout: LayoutMode = .auto
    @State private var confirmClear = false
    @State private var editing: Line?
    @State private var editText = ""
    @State private var showThem: Line?
    @State private var showLanguages = false

    /// Split, face-to-face layout when the phone lies flat; just the host's view when it's held.
    private var tableLayout: Bool {
        switch layout {
        case .table: true
        case .hand: false
        case .auto: pose.isFlat
        }
    }

    /// A hold-to-talk button for `role`, labelled in that person's language.
    private func talkButton(_ role: Role) -> TalkButton {
        let copy = vm.copy(for: role)
        return TalkButton(role: role, title: copy(ParticipantCopy.holdToTalk), holdingTitle: copy(ParticipantCopy.talking),
                          language: vm.pair.language(of: role).displayName(in: vm.pair.language(of: role).locale),
                          holding: vm.holding == role) { vm.talk(role, pressed: $0) }
    }

    private var showTalkButtons: Bool { vm.running && vm.pushToTalkActive }

    private var actions: CardActions {
        CardActions(
            replay: { vm.repeatTranslation($0) },
            swap: { line in Task { await vm.swapLanguage(line) } },
            edit: { line in editText = line.original; editing = line },
            show: { showThem = $0 },
            languages: { showLanguages = true })
    }

    var body: some View {
        VStack(spacing: 0) {
            if tableLayout {
                // The guest's half: everything in their language, flipped to face across the table.
                CaptionPane(viewer: .guest, copy: vm.copy(for: .guest), lines: vm.lines, playingToOther: vm.playingTo == .host, actions: actions,
                            swapAllowed: vm.capabilities.canSwapLanguage,
                            talkButtons: showTalkButtons ? [talkButton(.guest)] : [])
                    .participant(vm.pair.guest)
                    .rotationEffect(.degrees(180))
                    .background(Role.guest.tint.opacity(0.07))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            controls
            CaptionPane(viewer: .host, copy: vm.copy(for: .host), lines: vm.lines, playingToOther: vm.playingTo == .guest, actions: actions,
                        showThemButton: !tableLayout, swapAllowed: vm.capabilities.canSwapLanguage,
                        pairLabel: "\(vm.pair.host.displayName(in: .current)) ↔ \(vm.pair.guest.displayName(in: .current))",
                        talkButtons: !showTalkButtons ? [] : tableLayout ? [talkButton(.host)] : [talkButton(.host), talkButton(.guest)])
                .participant(vm.pair.host)
                .background(Role.host.tint.opacity(0.05))
        }
        .animation(.easeInOut(duration: 0.3), value: tableLayout)
        .onAppear { pose.start() }
        .sheet(isPresented: $showLanguages) { LanguageSetupView(assets: vm.assets) }
        .onChange(of: vm.needsSetup) { if vm.needsSetup { showLanguages = true; vm.needsSetup = false } }
        .confirmationDialog("Clear the conversation?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { vm.clear() }
        }
        .alert("Edit & resend", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("What was said", text: $editText)
            Button("Resend") {
                if let line = editing { Task { await vm.resend(line, text: editText) } }
                editing = nil
            }
            Button("Cancel", role: .cancel) { editing = nil }
        } message: {
            Text("Fix the words that were misheard; the translation is redone and played again.")
        }
        .fullScreenCover(item: $showThem) { line in
            ShowThemCard(line: line, closeText: vm.copy(for: .guest)(ParticipantCopy.tapToClose)) { showThem = nil }
                .participant(vm.pair.guest)
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            // While someone talks: a calm waveform, no half-recognized text (UX review: avoid repetition/garbage).
            Waveform(level: vm.micLevel, active: vm.running && vm.speaking)
                .frame(height: 28)
                .opacity(vm.running ? 1 : 0.25)

            HStack(spacing: 12) {
                Button {
                    if vm.running { vm.stop() } else { Task { await vm.start() } }
                } label: {
                    Label(vm.running ? "Stop" : "Start", systemImage: vm.running ? "stop.fill" : "mic.fill")
                        .frame(minWidth: 90)
                }
                .buttonStyle(.borderedProminent)
                .tint(vm.running ? .red : .accentColor)
                .controlSize(.large)

                Text(vm.status.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    Button { showLanguages = true } label: {
                        Label("Languages", systemImage: "globe")
                    }
                    .disabled(vm.running)
                    Button { vm.swapEars() } label: {
                        Label(vm.hostEar == .left ? "Swap ears (you: left)" : "Swap ears (you: right)",
                              systemImage: "arrow.left.arrow.right")
                    }
                    Picker("Layout", selection: $layout) {
                        ForEach(LayoutMode.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle(isOn: $vm.pushToTalk) { Label("Push to talk", systemImage: "hand.tap") }
                    Toggle(isOn: $vm.earCheckAtStart) { Label("Ear check at start", systemImage: "ear") }
                    if vm.running {
                        Button { Task { await vm.checkEars() } } label: { Label("Check ears now", systemImage: "bell") }
                    }
                    if !vm.pushToTalk {
                        Picker("Pause before translating", selection: $vm.endSilence) {
                            ForEach([0.5, 0.6, 0.8, 1.0, 1.2], id: \.self) { Text(String(format: "%.1f s", $0)).tag($0) }
                        }
                    }
                    Divider()
                    Button(role: .destructive) { confirmClear = true } label: {
                        Label("Clear conversation", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                }
            }

            // Only surface the route when something is wrong.
            if vm.running && !vm.headphonesConnected {
                Label("AirPods not connected — translations will play from the phone", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// Mic-level bars that breathe while someone is speaking.
struct Waveform: View {
    let level: Float
    let active: Bool
    private let bars = 24

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let loudness = CGFloat(max(0, min(1, (level + 60) / 45)))
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<bars, id: \.self) { i in
                    let wobble = 0.5 + 0.5 * sin(t * 9 + Double(i) * 0.7)
                    let height = active ? 0.15 + 0.85 * loudness * CGFloat(wobble) : 0.12
                    Capsule()
                        .fill(active ? Color.accentColor : Color.secondary.opacity(0.4))
                        .frame(width: 3)
                        .scaleEffect(y: height, anchor: .center)
                }
            }
            .animation(.easeOut(duration: 0.12), value: active)
        }
        .accessibilityLabel(active ? "Someone is speaking" : "Listening")
    }
}

/// One pane per person, always in that person's language. The newest card is large;
/// history is smaller and dimmed. Tapping a translated card plays it again.
struct CardActions {
    let replay: (Line) -> Void
    let swap: (Line) -> Void
    let edit: (Line) -> Void
    let show: (Line) -> Void
    let languages: () -> Void
}

struct CaptionPane: View {
    let viewer: Role
    let copy: ParticipantCopy
    let lines: [Line]
    let playingToOther: Bool
    let actions: CardActions
    var showThemButton = false
    /// The engine kept the other recognizers' transcripts.
    var swapAllowed = true
    /// Host pane only: the current languages, tappable to change them.
    var pairLabel: String?
    /// Push-to-talk buttons shown under this pane's captions.
    var talkButtons: [TalkButton] = []


    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if lines.isEmpty { welcome }
                    ForEach(lines) { line in
                        card(line, newest: line.id == lines.last?.id)
                    }
                    // Phone in hand: one tap shows the latest translation full-screen to turn towards them.
                    if showThemButton, let last = lines.last(where: { $0.speaker == .host && !$0.translation.isEmpty }) {
                        Button { actions.show(last) } label: {
                            Label(copy(ParticipantCopy.showThem), systemImage: "rectangle.portrait.rotate")
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if playingToOther {
                        Label(copy(ParticipantCopy.playing),
                              systemImage: "speaker.wave.2.fill")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .id("playing")
                    }
                }
                .padding()
            }
            .onChange(of: lines.last?.translation) { scroll(proxy) }
            .onChange(of: lines.last?.original) { scroll(proxy) }
            .onChange(of: playingToOther) { if playingToOther { withAnimation { proxy.scrollTo("playing", anchor: .bottom) } } }
        }
        .frame(maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            if !talkButtons.isEmpty {
                HStack(spacing: 12) { ForEach(talkButtons, id: \.role) { $0 } }
                    .padding(.horizontal).padding(.bottom, 8)
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        if let last = lines.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
    }

    /// First-run copy, in the viewer's own language.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(copy.welcomeTitle(viewer))
                .font(.title.weight(.bold))
            Text(copy.welcomeBody(viewer))
                .font(.title3)
                .foregroundStyle(.secondary)
            if let pairLabel {
                Button(action: actions.languages) {
                    Label(pairLabel, systemImage: "globe")
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func card(_ line: Line, newest: Bool) -> some View {
        let own = line.speaker == viewer
        let text = clean(own ? line.original : line.translation)
        if !text.isEmpty {
            Text(text)
                .font(own ? .callout : (newest ? .system(.title, design: .rounded).weight(.semibold) : .title3))
                .foregroundStyle(own || !newest ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
                .multilineTextAlignment(own ? .trailing : .leading)
                .contentShape(Rectangle())
                .onTapGesture { if !own { actions.replay(line) } }
                .contextMenu { menu(for: line, own: own) }
                .accessibilityHint(copy(own ? ParticipantCopy.hintOwn : ParticipantCopy.hintOther))
                .id(line.id)
        }
    }

    /// Long-press menu, labelled in the viewer's language.
    @ViewBuilder
    private func menu(for line: Line, own: Bool) -> some View {
        if !line.translation.isEmpty {
            Button { actions.replay(line) } label: {
                Label(copy(ParticipantCopy.playAgain), systemImage: "speaker.wave.2")
            }
        }
        if !line.alternates.isEmpty, swapAllowed {
            Button { actions.swap(line) } label: {
                Label(copy(ParticipantCopy.wrongLanguage), systemImage: "arrow.left.arrow.right")
            }
        }
        if own {
            Button { actions.edit(line) } label: {
                Label(copy(ParticipantCopy.editResend), systemImage: "pencil")
            }
        }
        if line.speaker == .host, !line.translation.isEmpty, viewer == .host {
            Button { actions.show(line) } label: { Label(copy(ParticipantCopy.showThem), systemImage: "rectangle.portrait.rotate") }
        }
        Button { UIPasteboard.general.string = own ? line.original : line.translation } label: {
            Label(copy(ParticipantCopy.copy), systemImage: "doc.on.doc")
        }
    }

    private func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}


/// Push-to-talk: hold while you speak, let go when done. Who holds it decides the language.
struct TalkButton: View {
    let role: Role
    let title: String
    let holdingTitle: String
    let language: String
    let holding: Bool
    let onChange: (Bool) -> Void
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: holding ? "waveform" : "mic.fill").font(.title2)
                .symbolEffect(.variableColor.iterative, isActive: holding)
            Text(holding ? holdingTitle : title).font(.headline).multilineTextAlignment(.center)
            Text(language).font(.caption).opacity(0.8)
        }
        .foregroundStyle(holding ? .white : role.tint)
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(holding ? role.tint : role.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
        .scaleEffect(holding ? 0.97 : 1)
        .animation(.easeOut(duration: 0.12), value: holding)
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !pressed else { return }
                pressed = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onChange(true)
            }
            .onEnded { _ in
                pressed = false
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onChange(false)
            })
        .accessibilityLabel("\(title), \(language)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Full-screen card in the guest's language to turn towards the other person when the phone is in your hand.
struct ShowThemCard: View {
    let line: Line
    let closeText: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Text(line.translation)
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.4)
            Text(line.original)
                .font(.title3)
                .foregroundStyle(.secondary)
            Spacer()
            Text(closeText)
                .font(.callout).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Role.guest.tint.opacity(0.08).ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }
}
