import Observation
import Security
import SwiftUI
import UserNotifications

@main
struct ProxyApp: App {
    @State private var proxy = ProxyModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView(mode: proxy.mode, jobs: proxy.assistant.jobs, shortcuts: proxy.shortcuts, checks: proxy.checks,
                     doing: proxy.assistant.doing, problem: proxy.problem ?? proxy.voice.problem,
                     level: { proxy.voice.level }, act: proxy.act)
        }
            // Coming back to Proxy is the emergency brake that works without the voice.
            .onChange(of: phase) { before, _ in if before == .background { proxy.assistant.stop() } }
    }
}

@MainActor @Observable
final class ProxyModel {
    let phone = PhoneLink()
    let voice = Voice()
    let assistant: Assistant
    private let island = Island()
    private(set) var shortcuts: [Shortcut] = Store.load("shortcuts") ?? Shortcut.starters
    private(set) var checks: [Check] = []
    private(set) var hasKey = APIKey.load() != nil
    private(set) var busy = false
    private(set) var problem: String?
    /// Only the name was said, so the next sentence is the command.
    @ObservationIgnored private var called = false

    init() {
        assistant = Assistant(phone: phone)
        assistant.onReply = { [weak self] in self?.finish($0) }
        island.onStop = { [weak self] in self?.assistant.stop() }
        voice.onHeard = { [weak self] text, finished in
            guard let self else { return }
            if assistant.running {
                if meansStop(text) {
                    assistant.stop()
                } else if finished, let more = commandAfterName(text), !more.isEmpty {
                    voice.say("Dobrze.")
                    assistant.add(more)
                }
            } else if finished, let command = commandAfterName(text) ?? (called || assistant.awaitsAnswer ? text : nil) {
                called = command.isEmpty
                // In another app the voice is the only sign that Proxy heard anything.
                voice.say(called ? "Słucham." : "Robię.")
                if !called { send(command) }
            }
        }
    }

    var mode: Mode {
        guard hasKey else { return .needsKey }
        switch phone.state {
        case .needsPairing: return .needsPairing
        case .pairing(let code): return .pairing(code: code)
        case .connecting: return .connecting
        case .idle, .ready: break
        }
        if let job = assistant.jobs.last {
            if assistant.running { return .working(job.request) }
            if assistant.awaitsAnswer, voice.heard.isEmpty, let question = job.reply { return .asking(question, aloud: voice.listens) }
        }
        guard voice.listens else { return busy ? .connecting : .off }
        return .listening(heard: voice.heard)
    }

    func act(_ command: Command) {
        switch command {
        case .save(let key): save(key: key)
        case .pair: pair()
        case .start: start()
        case .stop: stop()
        case .send(let text): send(text)
        case .startOver: assistant.startOver()
        case .delete(let job): assistant.delete(job)
        case .keep(let shortcut):
            if let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) { shortcuts[index] = shortcut } else { shortcuts.append(shortcut) }
            Store.save(shortcuts, as: "shortcuts")
        case .drop(let shortcut):
            shortcuts.removeAll { $0.id == shortcut }
            Store.save(shortcuts, as: "shortcuts")
        case .check: check()
        case .sample: voice.sample()
        }
    }

    private func start() {
        attempt {
            if !Prefs.speaks.value { await self.allowNotifications() }
            try await self.voice.start()
            do { try await self.phone.connect() } catch {
                self.voice.stop()
                throw error
            }
            try await self.voice.listen()
        }
    }

    private func stop() {
        assistant.stop()
        assistant.awaitsAnswer = false
        voice.stop()
        Task { await phone.disconnect() }
    }

    private func pair() {
        attempt {
            self.assistant.stop()
            // The open microphone keeps the pairing alive while the user is in Settings.
            try await self.voice.start()
            defer { self.voice.stop() }
            try await self.phone.pair()
        }
    }

    private func send(_ command: String) {
        guard let key = APIKey.load() else { hasKey = false; return }
        guard !assistant.running else { return }
        attempt {
            if !self.voice.listens { await self.allowNotifications() }
            let shown = await self.island.show(command) { self.assistant.running ? self.assistant.doing : "Zaczynam" }
            if !shown, !self.voice.on {
                try await self.voice.start() // an open microphone keeps Proxy awake too
                self.problem = "Dynamic Island nie działa, więc Proxy włącza na czas pracy mikrofon, ale nie słucha. W LiveContainer nightly włącz „Fix Background Processing Tasks” w ustawieniach Proxy."
            }
            self.assistant.run(command, key: key)
        }
    }

    /// No reply means that the words were not meant for Proxy.
    private func finish(_ reply: String?) {
        // What nobody reads aloud comes as a notification.
        if let reply, !(voice.listens && Prefs.speaks.value), UIApplication.shared.applicationState == .background { notify(reply) }
        if voice.listens {
            if let reply { voice.say(reply) }
            island.end(reply)
            return
        }
        Task {
            await phone.disconnect()
            // From here on iOS may suspend Proxy.
            island.end(reply)
            if voice.on, !voice.listens { voice.stop() }
        }
    }

    /// Everything Proxy needs, one by one, so the user sees which part is missing.
    private func check() {
        guard !assistant.running else { return }
        attempt {
            let steps: [(name: String, test: @MainActor () async throws -> Void)] = [
                ("Klucz API i model", { try await Assistant.test(key: APIKey.load() ?? "") }),
                ("Ekran i dotyk telefonu", {
                    try await self.phone.connect()
                    _ = try await self.phone.screenshot()
                }),
                ("Mikrofon", {
                    guard !self.voice.on else { return }
                    try await self.voice.start()
                    self.voice.stop()
                }),
                ("Rozpoznawanie polskiej mowy", { _ = try await self.voice.readyRecognizer() }),
                ("Dynamic Island", {
                    guard await self.island.show("Test Proxy", status: { "Dynamic Island działa" }) else {
                        throw Failure("Nie działa. W LiveContainer nightly włącz „Fix Background Processing Tasks” w ustawieniach Proxy. Bez tego tryb pisania włącza na czas pracy mikrofon.")
                    }
                    try await Task.sleep(for: .seconds(2))
                    self.island.end("Dynamic Island działa")
                })
            ]
            self.checks = steps.map { Check(id: $0.name, state: .waiting) }
            for (index, step) in steps.enumerated() {
                self.checks[index].state = .running
                do {
                    try await step.test()
                    self.checks[index].state = .passed
                } catch { self.checks[index].state = .failed(error.localizedDescription) }
            }
            if !self.voice.listens { await self.phone.disconnect() }
        }
    }

    private func allowNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    private func notify(_ reply: String) {
        let content = UNMutableNotificationContent()
        content.title = assistant.jobs.last?.request ?? "Proxy"
        content.body = reply
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func save(key: String?) {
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
