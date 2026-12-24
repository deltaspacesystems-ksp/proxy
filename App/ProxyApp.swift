import Observation
import Security
import SwiftUI

@main
struct ProxyApp: App {
    @State private var proxy = ProxyModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView(mode: proxy.mode, jobs: proxy.assistant.jobs, problem: proxy.problem,
                     level: { proxy.voice.level }, act: proxy.act)
        }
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
    private(set) var problem: String?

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

    var mode: Mode {
        guard hasKey else { return .needsKey }
        switch phone.state {
        case .needsPairing: return .needsPairing
        case .pairing(let code): return .pairing(code: code)
        case .connecting: return .connecting
        case .idle, .ready: break
        }
        guard voice.on else { return busy ? .connecting : .off }
        if let job = assistant.jobs.last {
            if assistant.running { return .working(job.request) }
            if assistant.awaitsAnswer, voice.heard.isEmpty, let question = job.reply { return .asking(question) }
        }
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
        }
    }

    private func start() {
        attempt {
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
        problem = nil
        assistant.run(command, key: key)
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
