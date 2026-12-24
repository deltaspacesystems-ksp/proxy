import AVFoundation
import SwiftUI

struct SettingsView: View {
    let checks: [Check]
    let link: Check.State
    let page: URL?
    let isReady: Bool
    let act: (Command) -> Void
    @AppStorage(Prefs.speaks) private var speaks: Bool
    @AppStorage(Prefs.rate) private var rate: Double
    @AppStorage(Prefs.voice) private var voice: String
    @AppStorage(Prefs.about) private var about: String
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var clearsHistory = false
    @State private var unlinks = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { ConnectView(link: link, page: page, act: act) } label: { Label("Połączenie z Claude", systemImage: "link") }
                    Link(destination: URL(string: "https://claude.ai/settings/usage")!) { Label("Zużycie planu", systemImage: "gauge.with.dots.needle.50percent") }
                } header: { Text("Claude Code") } footer: {
                    Text("Proxy korzysta z Twojego planu Claude. Model wybierasz w zadaniu na claude.ai. Sonnet zużywa mniej limitu niż Opus.")
                }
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
            Button("Odłącz Claude", role: .destructive) { unlinks = true }
                .confirmationDialog("Usunąć tokeny z tego telefonu? Konektor i zadanie usuń też na claude.ai, a urządzenie „proxy” w Tailscale.", isPresented: $unlinks, titleVisibility: .visible) {
                    Button("Odłącz", role: .destructive) { act(.unlink); dismiss() }
                }
        } footer: {
            Text(verbatim: "Proxy " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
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
                CheckMark(state: check.state).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(check.id)
                    if case .failed(let reason) = check.state { Text(reason).font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .overlay {
            if checks.isEmpty {
                ContentUnavailableView("Sprawdź, czy wszystko działa", systemImage: "stethoscope",
                                       description: Text("Proxy przetestuje swój adres, zadanie Claude, ekran, mikrofon, mowę i Dynamic Island. To nie zużywa limitu."))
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
