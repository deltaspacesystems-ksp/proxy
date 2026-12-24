import SafariServices
import SwiftUI

/// Three steps that let a normal Claude Code session use this phone. Done once.
struct ConnectView: View {
    /// Whether this phone can be reached from the internet.
    let link: Check.State
    /// A page to show on top.
    let page: URL?
    let act: (Command) -> Void
    @AppStorage(Prefs.address) private var address: String
    @AppStorage(Prefs.task) private var task: String
    @State private var token = ""
    @State private var copied: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Button { act(.openAddress) } label: {
                    HStack {
                        Text(link == .running ? "Zacznij od nowa" : "Włącz adres")
                        Spacer()
                        CheckMark(state: link)
                    }
                }
                switch link {
                case .running: Text("Zaloguj się i zezwól na Funnel. Potem poczekaj, aż adres zacznie działać.").font(.footnote).foregroundStyle(.secondary)
                case .failed(let reason): Text(reason).font(.footnote).foregroundStyle(.red)
                case .passed: Text(address).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                case .waiting: EmptyView()
                }
            } header: { Text("1. Adres tego iPhone’a") } footer: {
                Text("Claude musi znaleźć Twój telefon w internecie. Proxy dostaje własny szyfrowany adres dzięki Tailscale, wystarczy darmowe konto. Za pierwszym razem trwa to nawet 10 minut, więc zostaw Proxy otwarte.")
            }
            Section {
                copy("Kopiuj adres konektora", id: "address") { UIPasteboard.general.string = address + "/mcp" }
                copy("Kopiuj token konektora", id: "token") { act(.copyToken) }
                Button("Otwórz konektory w Claude") { act(.visit(URL(string: "https://claude.ai/customize/connectors"))) }
            } header: { Text("2. Konektor") } footer: {
                Text("W Claude dodaj własny konektor o nazwie Proxy. Wklej adres, jako logowanie wybierz „Authorization: Bearer” i wklej token. Potem ustaw jego narzędzia na „zawsze zezwalaj”. Zrób to tutaj, bez wychodzenia z Proxy, bo Claude od razu łączy się z telefonem. Token pozwala sterować telefonem, gdy Proxy działa, więc nikomu go nie dawaj. Ze schowka znika po 2 minutach.")
            }
            .disabled(link != .passed)
            Section {
                copy("Kopiuj instrukcję zadania", id: "task") { act(.copyInstructions) }
                Link("Otwórz zadania w Claude", destination: URL(string: "https://claude.ai/code/routines")!)
                TextField("Adres (Fire URL)", text: $task)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Token zadania", text: $token).textContentType(.password)
            } header: { Text("3. Zadanie Claude Code") } footer: {
                Text("Utwórz nowe zadanie i wklej instrukcję. Wybierz wyzwalacz API, dowolne repozytorium i model, np. Sonnet. Wśród konektorów zostaw tylko Proxy. Claude pokaże adres i token, a Ty wklej je tutaj. Najpierw skopiuj token, bo widać go tylko raz. Polecenia zużywają limit Twojego planu, bez dopłat za API.")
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
        .sheet(isPresented: Binding { page != nil } set: { if !$0 { act(.visit(nil)) } }) {
            if let page { SafariPage(url: page).id(page).ignoresSafeArea() }
        }
        .onDisappear { act(.closeAddress) }
    }

    private func copy(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button { action(); copied = id } label: {
            Label(title, systemImage: copied == id ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
        }
    }
}

/// Safari inside Proxy. In the real Safari iOS would suspend Proxy, and nobody could reach the phone.
private struct SafariPage: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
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
