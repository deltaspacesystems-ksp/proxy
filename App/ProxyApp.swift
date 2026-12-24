import Observation
import SwiftUI
import UniformTypeIdentifiers

@main
struct ProxyApp: App {
    @State private var proxy = ProxyModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView(mode: proxy.mode, jobs: proxy.assistant.jobs, shortcuts: proxy.shortcuts, checks: proxy.checks,
                     link: proxy.link, page: proxy.page,
                     doing: proxy.assistant.doing, problem: proxy.problem ?? proxy.voice.problem,
                     level: { proxy.voice.level }, act: proxy.act)
        }
            // Coming back to Proxy is the emergency brake that works without the voice.
            .onChange(of: phase) { before, _ in if before == .background { proxy.returned() } }
    }
}

@MainActor @Observable
final class ProxyModel {
    let phone = PhoneLink()
    let voice = Voice()
    let assistant: Assistant
    private let tunnel = Tunnel()
    private let island = Island()
    private let notices = Notices()
    private(set) var shortcuts: [Shortcut] = Store.load("shortcuts") ?? Shortcut.starters
    private(set) var checks: [Check] = []
    /// Whether this phone can be reached, while the user connects Claude.
    private(set) var link = Check.State.waiting
    private(set) var page: URL?
    private(set) var isLinked = Secret.task.load() != nil && claudeTaskURL(Prefs.task.value) != nil
    private(set) var busy = false
    private(set) var problem: String?
    @ObservationIgnored private var linking: Task<Void, Never>?
    /// Only the name was said, so the next sentence is the command.
    @ObservationIgnored private var called = false

    init() {
        assistant = Assistant(phone: phone, tunnel: tunnel)
        assistant.onReply = { [weak self] in self?.finish($0) }
        assistant.onQuestion = { [weak self] in self?.ask($0) }
        assistant.staysAwake = { [weak self] in self?.voice.listens ?? false }
        notices.onAnswer = { [weak self] in self?.assistant.reply($0) }
        island.onStop = { [weak self] in self?.assistant.stop() }
        voice.onHeard = { [weak self] text, finished in
            guard let self else { return }
            if assistant.running {
                if meansStop(text) {
                    assistant.stop()
                } else if finished, assistant.question != nil {
                    voice.say("Dobrze.")
                    assistant.reply(commandAfterName(text) ?? text)
                } else if finished, let more = commandAfterName(text), !more.isEmpty {
                    voice.say("Dobrze.")
                    assistant.add(more)
                }
            } else if finished, let command = commandAfterName(text) ?? (called ? text : nil) {
                called = command.isEmpty
                // In another app the voice is the only sign that Proxy heard anything.
                voice.say(called ? "Słucham." : "Robię.")
                if !called { send(command) }
            }
        }
    }

    var mode: Mode {
        guard isLinked else { return .needsClaude }
        switch phone.state {
        case .needsPairing: return .needsPairing
        case .pairing(let code): return .pairing(code: code)
        case .connecting: return .connecting
        case .idle, .ready: break
        }
        if assistant.running, let job = assistant.jobs.last {
            return assistant.question.map { .asking($0, aloud: voice.listens) } ?? .working(job.request)
        }
        guard voice.listens else { return busy ? .connecting : .off }
        return .listening(heard: voice.heard)
    }

    func act(_ command: Command) {
        switch command {
        case .openAddress: openAddress()
        case .closeAddress: closeAddress()
        case .visit(let url): page = url
        case .copyToken: copyToken()
        case .copyInstructions: UIPasteboard.general.string = CloudTask.instructions
        case .task(let token):
            if !Secret.task.save(token) { problem = "Nie udało się zapisać tokenu w Pęku kluczy." }
            isLinked = Secret.task.load() != nil
        case .unlink: unlink()
        case .pair: pair()
        case .start: start()
        case .stop: stop()
        case .send(let text): send(text)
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
            if !Prefs.speaks.value { await self.notices.allow() }
            try await self.voice.start()
            do {
                try await self.tunnel.connect()
                try await self.phone.connect()
            } catch {
                self.tunnel.disconnect()
                self.voice.stop()
                throw error
            }
            try await self.voice.listen()
        }
    }

    private func stop() {
        assistant.stop()
        voice.stop()
        Task { await disconnect() }
    }

    /// Coming back to Proxy stops Claude, unless it waits for an answer.
    func returned() {
        if assistant.question == nil { assistant.stop() }
    }

    private func disconnect() async {
        await phone.disconnect()
        tunnel.disconnect()
    }

    private func openAddress() {
        tunnel.disconnect()
        link = .running
        // Signing in and the first certificate take minutes, and a locked phone would stop them.
        UIApplication.shared.isIdleTimerDisabled = true
        linking?.cancel()
        linking = Task {
            do {
                try await tunnel.connect { [weak self] in self?.page = $0 }
                link = .passed
            } catch {
                guard !Task.isCancelled else { return }
                page = nil
                link = .failed(error.localizedDescription)
            }
        }
    }

    /// The phone is reachable only while the user connects Claude or Proxy works.
    private func closeAddress() {
        linking?.cancel()
        link = .waiting
        page = nil
        UIApplication.shared.isIdleTimerDisabled = false
        if !voice.listens, !assistant.running { tunnel.disconnect() }
    }

    private func copyToken() {
        guard let token = try? Secret.connectorToken() else { return }
        UIPasteboard.general.setItems([[UTType.plainText.identifier: token]],
                                      options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
    }

    private func unlink() {
        stop()
        Secret.task.save(nil)
        Secret.connector.save(nil)
        Prefs.task.set("")
        isLinked = false
        Task { await tunnel.forget() }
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
        if assistant.question != nil { assistant.reply(command); return }
        if assistant.running { assistant.add(command); return }
        attempt {
            if !self.voice.listens { await self.notices.allow() }
            let shown = await self.island.show(command) { self.assistant.running ? self.assistant.doing : "Zaczynam" }
            if !shown, !self.voice.on {
                try await self.voice.start() // an open microphone keeps Proxy awake too
                self.problem = "Dynamic Island nie działa, więc Proxy włącza na czas pracy mikrofon, ale nie słucha. W LiveContainer nightly włącz „Fix Background Processing Tasks” w ustawieniach Proxy."
            }
            self.assistant.run(command)
        }
    }

    private func finish(_ reply: String) {
        tell(reply)
        guard !voice.listens else { island.end(reply); return }
        Task {
            // Claude's last call still has to get its answer.
            try? await Task.sleep(for: .seconds(1))
            guard !assistant.running else { return }
            await disconnect()
            // From here on iOS may suspend Proxy.
            island.end(reply)
            if voice.on, !voice.listens { voice.stop() }
        }
    }

    private func ask(_ question: String) { tell(question, isQuestion: true) }

    /// What nobody reads aloud comes as a notification.
    private func tell(_ text: String, isQuestion: Bool = false) {
        if voice.listens, Prefs.speaks.value { voice.say(text); return }
        guard UIApplication.shared.applicationState == .background else { return }
        notices.show(assistant.jobs.last?.request ?? "Proxy", text, isQuestion: isQuestion)
    }

    /// Everything Proxy needs, one by one, so the user sees which part is missing.
    private func check() {
        guard !assistant.running else { return }
        attempt {
            let steps: [(name: String, test: @MainActor () async throws -> Void)] = [
                ("Adres iPhone’a w internecie", { try await self.tunnel.connect() }),
                ("Zadanie Claude Code", { try await CloudTask.test() }),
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
            if !self.voice.listens { await self.disconnect() }
        }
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
