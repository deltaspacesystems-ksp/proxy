import Observation
import Security
import SwiftUI

@main
struct ProxyApp: App {
    @State private var proxy = ProxyModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup { ProxyView(proxy: proxy) }
            // Coming back to Proxy is the emergency brake that works without the voice.
            .onChange(of: phase) { _, now in if now == .active { proxy.assistant.stop() } }
    }
}

@MainActor @Observable
final class ProxyModel {
    let phone = PhoneLink()
    let voice = Voice()
    let assistant: Assistant
    private(set) var hasKey = APIKey.load() != nil
    private(set) var busy = false
    var problem: String?

    init() {
        assistant = Assistant(phone: phone)
        assistant.onReply = { [weak self] in self?.voice.say($0) }
        voice.onHeard = { [weak self] text, finished in
            guard let self else { return }
            if assistant.running {
                if text.lowercased().contains("stop") { assistant.stop() }
            } else if finished, assistant.awaitsAnswer || text.range(of: "pro(x|ks)[yi]", options: [.regularExpression, .caseInsensitive]) != nil {
                // Without the name, a video or a person nearby could give Claude commands.
                // Polish speech recognition may write the name as it sounds: "proksi".
                send(text)
            }
        }
    }

    func start() {
        attempt {
            try await self.voice.start()
            do { try await self.phone.connect() } catch {
                self.voice.stop()
                throw error
            }
            try await self.voice.listen()
        }
    }

    func stop() {
        assistant.stop()
        voice.stop()
        Task { await phone.disconnect() }
    }

    func pair() {
        attempt {
            self.assistant.stop()
            // The open microphone keeps the pairing alive while the user is in Settings.
            try await self.voice.start()
            defer { self.voice.stop() }
            try await self.phone.pair()
        }
    }

    func send(_ command: String) {
        guard let key = APIKey.load() else { hasKey = false; return }
        problem = nil
        assistant.run(command, key: key)
    }

    func save(key: String?) {
        APIKey.save(key)
        hasKey = APIKey.load() != nil
        if key != nil, !hasKey { problem = "Nie udało się zapisać klucza w Pęku kluczy." }
    }

    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        problem = nil
        Task {
            do { try await work() } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

struct ProxyView: View {
    let proxy: ProxyModel
    @State private var key = ""
    @State private var command = ""

    var body: some View {
        NavigationStack {
            List {
                if let problem = proxy.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                if !proxy.hasKey { keySection } else {
                    pairingSection
                    if proxy.voice.on, proxy.phone.state == .ready { conversation }
                }
            }
            .navigationTitle("Proxy")
            .toolbar {
                Menu("Więcej", systemImage: "ellipsis.circle") {
                    Button("Nowa rozmowa") { proxy.assistant.startOver() }.disabled(proxy.assistant.running)
                    Button("Sparuj ponownie") { proxy.pair() }.disabled(proxy.busy)
                    Button("Usuń klucz API", role: .destructive) { proxy.save(key: nil) }
                }
            }
            .safeAreaInset(edge: .bottom) { if proxy.hasKey { controls } }
        }
    }

    private var keySection: some View {
        Section {
            SecureField("Klucz API Claude", text: $key)
            Button("Zapisz") {
                proxy.save(key: key.trimmingCharacters(in: .whitespacesAndNewlines))
                key = ""
            }.disabled(key.isEmpty)
        } footer: {
            Text("Klucz utworzysz na platform.claude.com. Zostaje w Pęku kluczy tego telefonu. Gdy Proxy działa, zrzuty ekranu i polecenia trafiają do Anthropic, a mowę może przetwarzać Apple. Zużycie płacisz osobno od abonamentu Claude.")
        }
    }

    @ViewBuilder private var pairingSection: some View {
        switch proxy.phone.state {
        case .needsPairing:
            Section("Pierwsze parowanie") {
                Text("1. Stuknij „Sparuj” i zapamiętaj kod.\n2. Otwórz Ustawienia → Prywatność i ochrona → Tryb programisty.\n3. Wybierz Proxy i wpisz kod, potem wróć tutaj.")
                Button("Sparuj") { proxy.pair() }.disabled(proxy.busy)
            }
        case .pairing(let code):
            Section("Wpisz w Trybie programisty") {
                if let code { Text(code).font(.system(.largeTitle, design: .monospaced).bold()).privacySensitive() }
                else { ProgressView("Przygotowuję kod…") }
            }
        case .connecting:
            ProgressView("Łączę się z ekranem…")
        case .idle:
            Text("Włącz LocalDevVPN i Wi-Fi, potem stuknij Start. Potem w dowolnej aplikacji mów „Proxy, …” i polecenie. Słowo „stop” albo powrót do Proxy przerywa pracę.")
                .foregroundStyle(.secondary)
        case .ready:
            EmptyView()
        }
    }

    @ViewBuilder private var conversation: some View {
        Section(proxy.voice.heard.isEmpty ? "Powiedz „Proxy, …”" : proxy.voice.heard) {
            HStack {
                TextField("albo wpisz polecenie", text: $command).onSubmit(send)
                Button("Wyślij", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).disabled(command.isEmpty || proxy.assistant.running)
            }
        }
        Section {
            ForEach(proxy.assistant.lines.reversed()) { line in
                Text(line.text)
                    .fontWeight(line.author == .user ? .semibold : .regular)
                    .foregroundStyle(line.author == .step ? .secondary : .primary)
            }
        }
    }

    private var controls: some View {
        Button {
            proxy.voice.on ? proxy.stop() : proxy.start()
        } label: {
            Text(proxy.voice.on ? "Zakończ" : "Start").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(proxy.voice.on ? .red : .accentColor)
        .disabled(proxy.busy)
        .padding()
    }

    private func send() {
        guard !command.isEmpty, !proxy.assistant.running else { return }
        proxy.send(command)
        command = ""
    }
}

/// The user's Claude API key, kept only in this device's Keychain.
@MainActor enum APIKey {
    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "proxy.claude", kSecAttrAccount: "api-key"
    ]

    static func load() -> String? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String?) {
        SecItemDelete(item as CFDictionary)
        guard let key, !key.isEmpty else { return }
        SecItemAdd(item.merging([
            kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { $1 } as CFDictionary, nil)
    }
}
