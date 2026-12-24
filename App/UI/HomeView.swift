import SwiftUI

enum Mode: Equatable {
    case needsKey, needsPairing, pairing(code: String?)
    case off, connecting, listening(heard: String), working(String), asking(String, aloud: Bool)
}

enum Command {
    case save(key: String?), pair, start, stop, send(String), startOver
    /// Nil deletes the whole history.
    case delete(Job.ID?)
    case keep(Shortcut), drop(Shortcut.ID), check, sample
}

/// Plain values in, commands out. Gallery/ shows every state of it without a phone link.
struct HomeView: View {
    let mode: Mode
    let jobs: [Job]
    var shortcuts: [Shortcut] = []
    var checks: [Check] = []
    var doing = ""
    let problem: String?
    var level: () -> Double = { 0 }
    let act: (Command) -> Void
    @State private var key = ""
    @State private var text = ""
    @State private var showsSettings = false
    @State private var edited: Shortcut?
    @FocusState private var focused: Bool
    @Namespace private var space
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Place { case history }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 32) {
                    hero
                    if let problem { warning(problem) }
                    switch mode {
                    case .needsKey: keyNote
                    case .needsPairing: pairingSteps
                    case .pairing: EmptyView()
                    default:
                        shortcutGrid
                        if !jobs.isEmpty { recent }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .animation(.smooth, value: mode)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { Backdrop(live: isLive) }
            .safeAreaBar(edge: .bottom) { controls.padding(.horizontal, 16).padding(.bottom, 8) }
            .navigationTitle("Proxy")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { bar }
            .navigationDestination(for: Place.self) { _ in HistoryView(jobs: jobs, act: act) }
            .navigationDestination(for: Job.ID.self) { id in
                if let job = jobs.first(where: { $0.id == id }) { JobView(job: job, isReady: isReady, act: act) }
            }
        }
        .tint(.primary)
        .sensoryFeedback(.impact, trigger: isLive)
        .sheet(isPresented: $showsSettings) {
            SettingsView(checks: checks, isReady: isReady, act: act)
                .navigationTransition(.zoom(sourceID: "settings", in: space))
        }
        .sheet(item: $edited) { shortcut in
            ShortcutEditor(shortcut: shortcut, isNew: !shortcuts.contains { $0.id == shortcut.id }, act: act)
        }
        .onChange(of: mode) { _, now in if case .asking(_, aloud: false) = now { focused = true } }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if mode != .needsKey {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: Place.history) { Label("Historia", systemImage: "clock.arrow.circlepath") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nowa rozmowa", systemImage: "square.and.pencil") { act(.startOver) }.disabled(!isReady || jobs.isEmpty)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Ustawienia", systemImage: "gearshape") { showsSettings = true }
            }
            .matchedTransitionSource(id: "settings", in: space)
        }
    }

    // MARK: What is going on

    private var hero: some View {
        VStack(spacing: 14) {
            if case .pairing(let code) = mode {
                pairingCode(code)
            } else {
                Orb(symbol: symbol, live: isLive, working: isWorking, level: level).padding(.vertical, 12)
            }
            Text(title)
                .font(title.count > 32 ? .title2.bold() : .largeTitle.bold())
                .contentTransition(.opacity)
            Text(detail).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var symbol: String {
        switch mode {
        case .needsKey: "key.fill"
        case .needsPairing, .pairing, .connecting: "iphone.gen3.radiowaves.left.and.right"
        case .off, .working: "hand.tap.fill"
        case .listening: "waveform"
        case .asking: "questionmark"
        }
    }

    private var title: String {
        switch mode {
        case .needsKey: "Podłącz Claude"
        case .needsPairing: "Sparuj iPhone’a"
        case .pairing: "Twój kod"
        case .off: "Co mam zrobić?"
        case .connecting: "Łączę się"
        case .listening(let heard): heard.isEmpty ? "Słucham" : heard
        case .working: "Pracuję"
        case .asking(let question, _): question
        }
    }

    private var detail: String {
        switch mode {
        case .needsKey: "Proxy myśli dzięki Claude. Potrzebuje Twojego klucza API z platform.claude.com."
        case .needsPairing: "Dzięki temu Proxy zobaczy ekran i będzie stukać za Ciebie. Robisz to tylko raz."
        case .pairing: "Wpisz go w Ustawieniach, w Trybie programisty."
        case .off: "Napisz polecenie albo stuknij mikrofon. Wi-Fi i LocalDevVPN muszą być włączone."
        case .connecting: "Szukam ekranu tego iPhone’a."
        case .listening: "Przejdź do dowolnej aplikacji i powiedz „Proxy” oraz polecenie."
        case .working(let request): doing.isEmpty ? request : doing
        case .asking(_, let aloud): aloud ? "Odpowiedz głosem albo napisz." : "Odpisz, a Proxy dokończy."
        }
    }

    private var isLive: Bool {
        switch mode {
        case .listening, .working, .asking(_, aloud: true): true
        default: false
        }
    }

    private var isWorking: Bool { if case .working = mode { true } else { false } }

    /// A new command can start now.
    private var isReady: Bool {
        switch mode {
        case .off, .listening, .asking: true
        default: false
        }
    }

    private func warning(_ problem: String) -> some View {
        Label(problem, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(.orange.opacity(0.3)), in: .rect(cornerRadius: 24))
    }

    // MARK: First run

    private var keyNote: some View {
        Text("Klucz zostaje w Pęku kluczy tego telefonu. Płacisz za zużycie, osobno od abonamentu Claude. Gdy Proxy działa, zrzuty ekranu i polecenia trafiają do Anthropic, a mowę może przetwarzać Apple.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private var pairingSteps: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array([
                "Stuknij „Pokaż kod” i zapamiętaj 6 cyfr.",
                "Otwórz Ustawienia → Prywatność i ochrona → Tryb programisty.",
                "Wybierz Proxy, wpisz kod i wróć tutaj."
            ].enumerated()), id: \.offset) { index, step in
                Label { Text(step) } icon: { 
                    Image(systemName: "\(index + 1).circle.fill")
                        .symbolRenderingMode(.palette).foregroundStyle(Look.onLive, Look.live)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    @ViewBuilder private func pairingCode(_ code: String?) -> some View {
        if let code {
            Text(code.prefix(3) + " " + code.dropFirst(3))
                .font(.system(size: 60, weight: .bold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .glassEffect(.regular, in: .rect(cornerRadius: 32))
                .privacySensitive()
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
        } else {
            ProgressView().controlSize(.extraLarge).frame(height: 120)
        }
    }

    // MARK: Requests

    private var shortcutGrid: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Skróty").font(.title3.bold())
                Spacer()
                Button("Nowy skrót", systemImage: "plus") { edited = Shortcut(title: "", command: "", symbol: "bolt") }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
            GlassEffectContainer(spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    ForEach(shortcuts) { tile($0) }
                }
            }
        }
    }

    private func tile(_ shortcut: Shortcut) -> some View {
        Button { use(shortcut) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: shortcut.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Look.onLive)
                    .frame(width: 38, height: 38)
                    .background(Look.live, in: .circle)
                Spacer(minLength: 0)
                Text(shortcut.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        .contextMenu {
            Button("Edytuj", systemImage: "pencil") { edited = shortcut }
            Button("Usuń", systemImage: "trash", role: .destructive) { act(.drop(shortcut.id)) }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ostatnie").font(.title3.bold())
            VStack(spacing: 0) {
                ForEach(Array(jobs.suffix(3).reversed().enumerated()), id: \.element.id) { index, job in
                    if index > 0 { Divider().padding(.leading, 16) }
                    NavigationLink(value: job.id) { JobRow(job: job).padding(16).contentShape(.rect) }.buttonStyle(.plain)
                }
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
        }
    }

    // MARK: Controls within reach of the thumb

    @ViewBuilder private var controls: some View {
        switch mode {
        case .needsKey:
            VStack(spacing: 12) {
                SecureField("Klucz API", text: $key, prompt: Text("sk-ant-…"))
                    .textContentType(.password)
                    .focused($focused)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 54)
                    .glassEffect(.regular.interactive(), in: .capsule)
                MainButton(title: "Zapisz klucz") {
                    act(.save(key: key.trimmingCharacters(in: .whitespacesAndNewlines)))
                    key = ""
                    focused = false
                }
                .disabled(key.isEmpty)
            }
        case .needsPairing: MainButton(title: "Pokaż kod") { act(.pair) }
        case .pairing: EmptyView()
        default: composer
        }
    }

    private var composer: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Napisz polecenie", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .submitLabel(.send)
                    .disabled(isWorking)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 15)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 27))
                    // A growing field gets Return as text. Pasted text that ends with a new line must not send itself.
                    .onChange(of: text) { was, now in if now == was + "\n" { text = was; send() } }
                Button(action: press) {
                    Group {
                        if mode == .connecting { ProgressView() } else {
                            Image(systemName: hasText ? "arrow.up" : isLive ? "stop.fill" : "mic.fill")
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isLive || hasText ? Look.onLive : Color.primary)
                    .frame(width: 54, height: 54)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(isLive || hasText ? .regular.tint(Look.live).interactive() : .regular.interactive(), in: .circle)
                .disabled(mode == .connecting)
                .accessibilityLabel(hasText ? "Wyślij" : isLive ? "Zakończ" : "Słuchaj")
            }
        }
        .animation(.smooth, value: hasText)
    }

    private var hasText: Bool { !isWorking && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func press() {
        if hasText { send() } else { act(isLive ? .stop : .start) }
    }

    private func send() {
        guard hasText, isReady else { return }
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        focused = false
        act(.send(command))
    }

    private func use(_ shortcut: Shortcut) {
        if shortcut.command.hasSuffix("…") {
            text = String(shortcut.command.dropLast())
            focused = true
        } else if isReady {
            act(.send(shortcut.command))
        }
    }
}
