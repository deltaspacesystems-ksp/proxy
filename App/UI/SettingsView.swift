import AVFoundation
import SwiftUI

struct SettingsView: View {
    let checks: [Check]
    let isReady: Bool
    let act: (Command) -> Void
    @AppStorage(Prefs.model) private var model: String
    @AppStorage(Prefs.web) private var web: Bool
    @AppStorage(Prefs.limit) private var limit: Double
    @AppStorage(Prefs.speaks) private var speaks: Bool
    @AppStorage(Prefs.rate) private var rate: Double
    @AppStorage(Prefs.voice) private var voice: String
    @AppStorage(Prefs.about) private var about: String
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var clearsHistory = false
    @State private var removesKey = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                claude
                usage
                speech
                Section {
                    TextField("Np. Ania to moja siostra. Muzyki słucham w Spotify. Nie otwieraj aplikacji banku.", text: $about, axis: .vertical)
                        .lineLimit(3...12)
                } header: { Text("Co Proxy ma wiedzieć") } footer: {
                    Text("Możesz też powiedzieć „Proxy, zapamiętaj, że…”. Nie wpisuj tu haseł. Te notatki trafiają do Claude razem z poleceniami.")
                }
                Section("Telefon") {
                    NavigationLink { CheckView(checks: checks, isReady: isReady, act: act) } label: {
                        Label("Sprawdź połączenie", systemImage: "stethoscope")
                    }
                    Button("Sparuj ponownie", systemImage: "iphone.gen3.radiowaves.left.and.right") { act(.pair); dismiss() }
                        .disabled(!isReady)
                }
                removal
            }
            .navigationTitle("Ustawienia")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Gotowe", systemImage: "checkmark") { dismiss() } }
            }
        }
        .tint(Look.accent)
        .onAppear { voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "pl-PL" } }
    }

    private var claude: some View {
        Section("Model Claude") {
            Picker("Model", selection: $model) {
                choice("Dokładny", "Opus 5.6, najlepszy do trudnych zadań").tag(Prefs.opus)
                choice("Szybki", "Sonnet 5.6, o połowę tańszy").tag(Prefs.sonnet)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private var usage: some View {
        Section {
            Toggle("Szukaj w internecie", isOn: $web).tint(Look.live)
            Picker("Limit na polecenie", selection: $limit) {
                ForEach([0.25, 0.5, 1, 2, 5], id: \.self) { Text($0.dollars).tag($0) }
                Text("Bez limitu").tag(0.0)
            }
            LabeledContent("W tym miesiącu", value: Spending.thisMonth.dollars)
        } header: { Text("Zużycie") } footer: {
            Text("Koszty to szacunek Proxy. Dokładny rachunek jest na platform.claude.com. Po przekroczeniu limitu Proxy przerywa i pyta, czy działać dalej.")
        }
    }

    private var speech: some View {
        Section("Głos") {
            Toggle("Czytaj odpowiedzi", isOn: $speaks).tint(Look.live)
            if speaks {
                Picker("Lektor", selection: $voice) {
                    Text("Systemowy").tag("")
                    ForEach(voices, id: \.identifier) { Text($0.name).tag($0.identifier) }
                }
                Slider(value: $rate, in: 0.35...0.65) { Text("Tempo") } minimumValueLabel: {
                    Image(systemName: "tortoise").accessibilityLabel("Wolno")
                } maximumValueLabel: {
                    Image(systemName: "hare").accessibilityLabel("Szybko")
                }
                .tint(Look.live)
                Button("Posłuchaj", systemImage: "speaker.wave.2") { act(.sample) }
            }
        }
    }

    private var removal: some View {
        Section {
            Button("Wyczyść historię", role: .destructive) { clearsHistory = true }
                .confirmationDialog("Usunąć całą historię? Tego nie da się cofnąć.", isPresented: $clearsHistory, titleVisibility: .visible) {
                    Button("Usuń historię", role: .destructive) { act(.delete(nil)) }
                }
            Button("Usuń klucz API", role: .destructive) { removesKey = true }
                .confirmationDialog("Usunąć klucz API z tego telefonu?", isPresented: $removesKey, titleVisibility: .visible) {
                    Button("Usuń klucz", role: .destructive) { act(.save(key: nil)); dismiss() }
                }
        } footer: {
            Text(verbatim: "Proxy " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
    }

    private func choice(_ name: String, _ about: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(about).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// One thing Proxy needs in order to work.
struct Check: Identifiable, Equatable {
    enum State: Equatable { case waiting, running, passed, failed(String) }
    let id: String
    var state: State
}

struct CheckView: View {
    let checks: [Check]
    let isReady: Bool
    let act: (Command) -> Void

    var body: some View {
        List(checks) { check in
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Group {
                    switch check.state {
                    case .waiting: Image(systemName: "circle.dashed").foregroundStyle(.secondary).accessibilityLabel("Czeka")
                    case .running: ProgressView()
                    case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Działa")
                    case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Nie działa")
                    }
                }
                .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(check.id)
                    if case .failed(let reason) = check.state { Text(reason).font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .overlay {
            if checks.isEmpty {
                ContentUnavailableView("Sprawdź, czy wszystko działa", systemImage: "stethoscope",
                                       description: Text("Proxy przetestuje klucz, ekran, mikrofon, mowę i Dynamic Island. To nic nie kosztuje."))
            }
        }
        .safeAreaBar(edge: .bottom) {
            MainButton(title: checks.isEmpty ? "Sprawdź" : "Sprawdź jeszcze raz") { act(.check) }
                .disabled(!isReady)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .navigationTitle("Połączenie")
        .toolbarTitleDisplayMode(.inline)
    }
}
