import SwiftUI

enum Mode: Equatable {
    case needsKey, needsPairing, pairing(code: String?)
    case off, connecting, listening(heard: String), working(String), asking(String, aloud: Bool)
}

enum Command {
    case save(key: String?), pair, start, stop, send(String), startOver
}

/// Plain values in, commands out. Gallery/ shows every state of it without a phone link.
struct HomeView: View {
    let mode: Mode
    let jobs: [Job]
    let problem: String?
    var level: () -> Double = { 0 }
    let act: (Command) -> Void
    @State private var key = ""
    @State private var text = ""
    /// Commands are typed, not spoken. Remembered, because it is a habit.
    @AppStorage("writing") private var writing = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(title).font(.headline1).contentTransition(.opacity)
                        if let detail { Text(detail).font(.title3).foregroundStyle(Look.quiet) }
                    }
                    if let problem { warning(problem) }
                    switch mode {
                    case .needsKey: keyField
                    case .needsPairing: pairingSteps
                    case .pairing(let code): pairingCode(code)
                    default: if jobs.isEmpty { examples } else { history }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.smooth, value: mode)
            }
            .background(Look.paper)
            .foregroundStyle(Look.ink)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { bottom.padding(.horizontal, 24).padding(.bottom, 8) }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Text("Proxy").font(.mark).fixedSize() }
                    .sharedBackgroundVisibility(.hidden)
                if mode != .needsKey {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Więcej", systemImage: "ellipsis") {
                            Button("Nowa rozmowa", systemImage: "plus.bubble") { act(.startOver) }.disabled(jobs.isEmpty || isWorking)
                            Button("Sparuj ponownie", systemImage: "iphone.radiowaves.left.and.right") { act(.pair) }
                            Button("Usuń klucz API", systemImage: "key.slash", role: .destructive) { act(.save(key: nil)) }
                        }
                    }
                }
            }
        }
        .tint(Look.ink)
    }

    // MARK: What is going on

    private var title: String {
        switch mode {
        case .needsKey: "Podłącz Claude"
        case .needsPairing: "Sparuj iPhone’a"
        case .pairing: "Twój kod"
        case .off: writing ? "Co zrobić?" : "Wyłączony"
        case .connecting: "Łączę się"
        case .listening(let heard): heard.isEmpty ? "Słucham" : heard
        case .working: "Pracuję"
        case .asking(let question, _): question
        }
    }

    private var detail: String? {
        switch mode {
        case .needsKey: "Proxy myśli dzięki Claude. Potrzebuje Twojego klucza API z platform.claude.com."
        case .needsPairing: "Dzięki temu Proxy zobaczy ekran i będzie stukać za Ciebie. Robisz to tylko raz."
        case .pairing: "Wpisz go w Ustawieniach, w Trybie programisty."
        case .off where writing: "Proxy zrobi to w innych aplikacjach i da znać powiadomieniem. Wcześniej włącz Wi-Fi i LocalDevVPN."
        case .off: "Proxy nic nie słyszy i nie widzi. Przed startem włącz Wi-Fi i LocalDevVPN."
        case .connecting: "Szukam ekranu tego iPhone’a."
        case .listening(let heard): heard.isEmpty ? "Przejdź do dowolnej aplikacji i powiedz „Proxy” oraz polecenie." : nil
        case .working(let request): request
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

    private func warning(_ problem: String) -> some View {
        Label(problem, systemImage: "exclamationmark.triangle.fill")
            .font(.callout.weight(.medium))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Look.ink, lineWidth: 1.5) }
    }

    // MARK: First run

    private var keyField: some View {
        VStack(alignment: .leading, spacing: 16) {
            SecureField("Klucz API", text: $key, prompt: Text("sk-ant-…"))
                .textContentType(.password)
                .focused($focused)
                .padding(.horizontal, 20)
                .frame(minHeight: 56)
                .background(Look.card, in: .rect(cornerRadius: 18, style: .continuous))
            Text("Klucz zostaje w Pęku kluczy tego telefonu. Płacisz za zużycie, osobno od abonamentu Claude. Gdy Proxy działa, zrzuty ekranu i polecenia trafiają do Anthropic, a mowę może przetwarzać Apple.")
                .font(.footnote)
                .foregroundStyle(Look.quiet)
        }
    }

    private var pairingSteps: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array([
                "Stuknij „Pokaż kod” i zapamiętaj 6 cyfr.",
                "Otwórz Ustawienia → Prywatność i ochrona → Tryb programisty.",
                "Wybierz Proxy, wpisz kod i wróć tutaj."
            ].enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("\(index + 1)").font(.mark).frame(width: 20, alignment: .leading)
                    Text(step).font(.body)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func pairingCode(_ code: String?) -> some View {
        if let code {
            Text(code.prefix(3) + " " + code.dropFirst(3))
                .font(.system(size: 64, weight: .bold).width(.expanded).monospacedDigit())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .privacySensitive()
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
        } else {
            ProgressView().controlSize(.large)
        }
    }

    // MARK: Requests

    private var examples: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Na przykład").font(.subheadline).foregroundStyle(Look.quiet)
            ForEach(["Włącz budzik na siódmą", "Napisz do Ani, że się spóźnię", "Puść moją playlistę w Spotify"], id: \.self) { example in
                Text(writing ? example : "„Proxy, \(example.prefix(1).lowercased() + example.dropFirst())”").font(.title3.weight(.medium))
            }
        }
    }

    private var history: some View {
        LazyVStack(spacing: 12) {
            ForEach(jobs.reversed()) { job in
                NavigationLink { JobView(job: job) } label: {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(job.request).font(.request)
                            if let reply = job.reply { Text(reply).font(.subheadline).lineLimit(3) }
                            Text(job.summary).font(.footnote).foregroundStyle(Look.quiet).padding(.top, 2)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let step = job.steps.last {
                            PhoneFrame(screen: job.lastScreen ?? step.screen, width: 46)
                        }
                    }
                    .padding(16)
                    .background(Look.card, in: .rect(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Controls within reach of the thumb

    @ViewBuilder private var bottom: some View {
        switch mode {
        case .needsKey:
            Button("Zapisz klucz") {
                act(.save(key: key.trimmingCharacters(in: .whitespacesAndNewlines)))
                key = ""
                focused = false
            }
            .buttonStyle(WideButton())
            .disabled(key.isEmpty)
        case .needsPairing:
            Button("Pokaż kod") { act(.pair) }.buttonStyle(WideButton())
        case .pairing:
            EmptyView()
        default:
            if writing { writer } else { dock }
        }
    }

    private var dock: some View {
        ZStack {
            Button { act(isLive ? .stop : .start) } label: {
                TouchPoint(live: isLive, working: isWorking, level: level)
                    .overlay {
                        if mode == .connecting {
                            ProgressView().tint(Look.paper)
                        } else {
                            Image(systemName: isLive ? "stop.fill" : "mic.fill")
                                .font(.title2)
                                .foregroundStyle(isLive ? Look.onLive : Look.paper)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(mode == .connecting)
            .accessibilityLabel(isLive ? "Zakończ" : "Start")
            HStack {
                Button("Napisz", systemImage: "keyboard") { writing = true }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 52, height: 52)
                    .glassEffect(.regular.interactive(), in: .circle)
                Spacer()
            }
        }
    }

    private var writer: some View {
        HStack(alignment: .bottom, spacing: 4) {
            Button("Mów", systemImage: "mic") { writing = false }
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: 44, height: 44)
                .padding([.leading, .bottom], 6)
            TextField("Polecenie dla Proxy", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .padding(.vertical, 16)
            Button(isWorking ? "Zatrzymaj" : "Wyślij", systemImage: isWorking ? "stop.fill" : "arrow.up") {
                if isWorking { act(.stop) } else { send() }
            }
            .labelStyle(.iconOnly)
            .font(.headline)
            .foregroundStyle(isLive ? Look.onLive : Look.paper)
            .frame(width: 44, height: 44)
            .background(isLive ? Look.live : Look.ink, in: .circle)
            .padding([.trailing, .bottom], 6)
            .disabled(mode == .connecting)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 28, style: .continuous))
        .onAppear { focused = true }
        .onChange(of: text) { _, now in if now.last == "\n" { text.removeLast(); send() } } // Return in a growing field
    }

    private func send() {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isWorking, mode != .connecting else { return }
        text = ""
        focused = false
        act(.send(command))
    }
}
