import SwiftUI

/// Three steps that let a normal Claude Code session use this phone. Done once.
struct ConnectView: View {
    /// Whether the relay answered.
    let relay: Check.State
    let act: (Command) -> Void
    @AppStorage(Prefs.relay) private var address: String
    @AppStorage(Prefs.task) private var task: String
    @State private var token = ""
    @State private var copied: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                field("https://….workers.dev", text: $address)
                Button { act(.relay) } label: {
                    HStack {
                        Text("Połącz z przekaźnikiem")
                        Spacer()
                        CheckMark(state: relay)
                    }
                }
                .disabled(relayURL(address) == nil || relay == .running)
                if case .failed(let reason) = relay { Text(reason).font(.footnote).foregroundStyle(.red) }
            } header: { Text("1. Przekaźnik") } footer: {
                Text("Mały serwer na Twoim darmowym koncie Cloudflare. Tylko przekazuje polecenia i zrzuty ekranu między Claude a tym telefonem, niczego nie zapisuje. Pierwszy telefon, który się z nim połączy, staje się jego właścicielem.")
            }
            Section {
                copy("Kopiuj adres konektora", id: "address") { UIPasteboard.general.string = (relayURL(address)?.absoluteString ?? "") + "/mcp" }
                copy("Kopiuj token konektora", id: "token") { act(.copyToken) }
                Link("Otwórz konektory w Claude", destination: URL(string: "https://claude.ai/customize/connectors")!)
            } header: { Text("2. Konektor") } footer: {
                Text("W Claude dodaj własny konektor o nazwie Proxy. Wklej adres, jako logowanie wybierz „Authorization: Bearer” i wklej token. Potem ustaw jego narzędzia na „zawsze zezwalaj”. Token pozwala sterować telefonem, gdy Proxy działa, więc nikomu go nie dawaj. Ze schowka znika po 2 minutach.")
            }
            .disabled(relay != .passed)
            Section {
                copy("Kopiuj instrukcję zadania", id: "task") { act(.copyInstructions) }
                Link("Otwórz zadania w Claude", destination: URL(string: "https://claude.ai/code/routines")!)
                field("Adres (Fire URL)", text: $task)
                SecureField("Token zadania", text: $token).textContentType(.password)
            } header: { Text("3. Zadanie Claude Code") } footer: {
                Text("Utwórz nowe zadanie i wklej instrukcję. Wybierz wyzwalacz API, dowolne repozytorium i model, np. Sonnet. Wśród konektorów zostaw tylko Proxy. Claude pokaże adres i token, a Ty wklej je tutaj. Polecenia zużywają limit Twojego planu, bez dopłat za API.")
            }
        }
        .navigationTitle("Połączenie z Claude")
        .toolbarTitleDisplayMode(.inline)
        .tint(Look.accent)
        .sensoryFeedback(.success, trigger: copied) { _, now in now != nil }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Zapisz", systemImage: "checkmark") { act(.task(token: token.trimmingCharacters(in: .whitespacesAndNewlines))); dismiss() }
                    .disabled(claudeTaskURL(task) == nil || token.isEmpty)
            }
        }
    }

    private func field(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    private func copy(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button { action(); copied = id } label: {
            Label(title, systemImage: copied == id ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
        }
    }
}

struct CheckMark: View {
    let state: Check.State

    var body: some View {
        switch state {
        case .waiting: Image(systemName: "circle.dashed").foregroundStyle(.secondary).accessibilityLabel("Czeka")
        case .running: ProgressView()
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Działa")
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Nie działa")
        }
    }
}
