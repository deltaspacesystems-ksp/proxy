import Foundation
import Observation
import UIKit

/// The user's requests. Claude Code works on them in the cloud and calls the tools below through Server.
@MainActor @Observable
final class Assistant {
    private(set) var jobs: [Job] = Store.load("history") ?? []
    private(set) var running = false
    /// A few words about the current move.
    private(set) var doing = ""
    /// Claude waits for the user's answer to it.
    private(set) var question: String?
    @ObservationIgnored var onQuestion: (String) -> Void = { _ in }
    @ObservationIgnored var onReply: (String) -> Void = { _ in }
    /// Proxy stays awake after a reply, so Claude can wait for the next request instead of starting anew.
    @ObservationIgnored var staysAwake: () -> Bool = { false }

    @ObservationIgnored private let phone: PhoneLink
    @ObservationIgnored private let tunnel: Tunnel
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var lastCall = Date.distantPast
    @ObservationIgnored private var shot: (size: CGSize, jpeg: Data)?

    @ObservationIgnored private var answer: String?
    @ObservationIgnored private var additions: [String] = []
    @ObservationIgnored private var next: String?
    @ObservationIgnored private var waitsForNext = false

    /// Goes out with the request and comes back with Claude's first call, so an old conversation cannot act on a new request.
    @ObservationIgnored private var code = ""
    /// The conversation that works on the current request, nil until its first call.
    @ObservationIgnored private var session: String?
    @ObservationIgnored private var stopped: Set<String> = []

    init(phone: PhoneLink, tunnel: Tunnel) {
        self.phone = phone
        self.tunnel = tunnel
        tunnel.server.onCall = { [weak self] in await self?.handle($0) ?? .failure("Proxy was closed.") }
    }

    // MARK: The user's side

    func run(_ command: String) {
        guard !running else { return }
        let previous = jobs.last
        begin(command)
        if waitsForNext { next = command; return }
        session = nil
        code = String((0..<6).compactMap { _ in "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".randomElement() })
        starting = Task {
            do {
                try await tunnel.connect()
                try await phone.connect()
                try Task.checkCancellation()
                let url = try await CloudTask.start(message(command, after: previous))
                updateJob { $0.session = url }
                doing = "Claude startuje"
            } catch {
                if !Task.isCancelled { end(error.localizedDescription) }
            }
        }
    }

    /// Claude reads it together with the result of its current move.
    func add(_ words: String) {
        if running { additions.append(words) }
    }

    func reply(_ words: String) {
        if question != nil { answer = words }
    }

    func stop() {
        guard running else { return }
        abandon()
        end("Zatrzymane.")
    }

    func delete(_ id: Job.ID?) {
        guard !running else { return }
        jobs.removeAll { id == nil || $0.id == id }
        Store.save(jobs, as: "history")
    }

    private func message(_ command: String, after previous: Job?) -> String {
        var lines = ["Request code: \(code)", "Time: \(Date.now.formatted(date: .complete, time: .shortened))", "Request: \(command)"]
        if !Prefs.about.value.isEmpty { lines.append("What I want you to know:\n\(Prefs.about.value)") }
        if let previous, let reply = previous.reply, previous.started > Date.now - 1800 {
            lines.append("Shortly before, I asked: \(previous.request)\nYou answered: \(reply)")
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: Requests

    private func begin(_ request: String) {
        running = true
        doing = "Budzę Claude"
        question = nil; answer = nil; next = nil; additions = []; shot = nil
        lastCall = .now
        if jobs.count >= 200 { jobs.removeFirst() }
        // Only the last 20 requests keep their pictures, and only until Proxy is closed.
        if jobs.count >= 20 { jobs[jobs.count - 20].dropPictures() }
        jobs.append(Job(request: request))
        watch = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                // A question is asked again every 100 seconds, so silence means the same while one is open.
                guard !Task.isCancelled, lastCall < Date.now - 180 else { continue }
                abandon()
                end("Claude nie odzywa się od 3 minut. Otwórz sesję w Claude i sprawdź, czy na coś czeka.")
            }
        }
    }

    private func end(_ reply: String) {
        guard running else { return }
        running = false
        question = nil
        watch?.cancel()
        updateJob {
            $0.reply = reply
            $0.lastScreen = shot?.jpeg
            $0.seconds = Int(Date().timeIntervalSince($0.started))
        }
        Store.save(jobs, as: "history")
        onReply(reply)
    }

    /// Claude's conversation may go on for a while, but it cannot touch the phone any more.
    private func abandon() {
        starting?.cancel()
        tunnel.server.interrupt()
        if let session { stopped.insert(session) }
        code = ""
    }

    private func updateJob(_ change: (inout Job) -> Void) {
        guard !jobs.isEmpty else { return }
        change(&jobs[jobs.count - 1])
    }

    // MARK: Claude's side

    private static let refusal = Server.Answer.failure("The user stopped this request. End your turn now and call no more tools.")

    private func handle(_ call: Server.Call) async -> Server.Answer {
        if let given = call.input["request"] as? String, !given.isEmpty {
            guard running, given == code else { return Self.refusal }
            session = call.session
        } else if stopped.contains(call.session) {
            return Self.refusal
        } else if !running {
            // The user asked in the Claude app instead of Proxy. Without a name the caller could be a stopped conversation.
            guard !call.session.isEmpty, call.name != "finish" else { return .text("Done. End your turn now.") }
            begin("Polecenie z aplikacji Claude")
            session = call.session
        } else if session != call.session {
            return .failure("Call look with the request code of your request first.")
        }
        lastCall = .now
        defer { lastCall = .now }
        do {
            switch call.name {
            case "look": return try await look(call.input)
            case "act": return try await act(call.input)
            case "ask_user": return await ask(call.input)
            case "remember": return try remember(call.input["fact"])
            case "finish": return await finish(call.input)
            default: return .failure("This version of Proxy does not know \(call.name). Tell the user to update it.")
            }
        } catch {
            return running ? .failure(Self.explain(error)) : Self.refusal
        }
    }

    private static func explain(_ error: Error) -> String {
        (error as? ComputerAction.Invalid)?.message ?? error.localizedDescription
    }

    private func look(_ input: [String: Any]) async throws -> Server.Answer {
        try await leaveProxy()
        doing = "Patrzy na ekran"
        var region: CGRect?
        if let raw = input["region"] {
            guard let shot else { throw ComputerAction.Invalid(message: "Take a full screenshot before you enlarge a part of it.") }
            region = try ComputerAction.region(raw, size: shot.size)
        }
        let image = try await screenshot(of: region)
        return Server.Answer(content: news() + [image])
    }

    /// Runs the actions in order and stops at the first failure.
    private func act(_ input: [String: Any]) async throws -> Server.Answer {
        guard let actions = input["actions"] as? [[String: Any]], !actions.isEmpty else {
            throw ComputerAction.Invalid(message: "actions must be a list of at least one action.")
        }
        guard let size = shot?.size else { throw ComputerAction.Invalid(message: "Call look first.") }
        try await leaveProxy()
        let note = input["note"] as? String
        doing = note ?? "Pracuje"
        var report = "Done."
        for (index, raw) in actions.enumerated() {
            do {
                let action = try ComputerAction(raw, size: size)
                updateJob { $0.steps.append(Job.Step(screen: shot?.jpeg, action: action, note: index == 0 ? note : nil)) }
                try await phone.perform(action)
            } catch {
                report = "Action \(index + 1) failed: \(Self.explain(error)) The actions after it were not performed."
            }
            guard running else { return Self.refusal }
            if report != "Done." { break }
        }
        let image = try await screenshot()
        var answer = Server.Answer.text(report)
        answer.content += news() + [image]
        answer.failed = report != "Done."
        return answer
    }

    private func ask(_ input: [String: Any]) async -> Server.Answer {
        guard let asked = input["question"] as? String, !asked.isEmpty else { return .failure("question is required.") }
        if question != asked {
            question = asked
            answer = nil
            onQuestion(asked)
        }
        let words = await wait { self.answer }
        guard running else { return Self.refusal }
        guard let words else {
            return .text("No answer yet. Call ask_user again with the same question to keep waiting. After five times call finish and say what you are waiting for.")
        }
        question = nil
        doing = "Pracuje"
        return .text("The user answered: \(words)\nThe phone may show something else now, so look before you go on.")
    }

    private func finish(_ input: [String: Any]) async -> Server.Answer {
        guard let reply = input["answer"] as? String, !reply.isEmpty else { return .failure("answer is required.") }
        let sources = (input["sources"] as? [String] ?? []).compactMap(URL.init(string:)).filter { $0.scheme == "https" || $0.scheme == "http" }
        updateJob { $0.sources = sources }
        end(reply)
        guard staysAwake() else { return .text("Done. End your turn now.") }
        waitsForNext = true
        let command = await wait { self.next }
        waitsForNext = false
        next = nil
        guard let command, running else { return .text("Done. The user asked for nothing more. End your turn now.") }
        return .text("The user's next request: \(command)\nLook at the screen again first, and call finish at the end as before.")
    }

    /// Claude Code moves calls that take over two minutes to the background, so this ends earlier.
    private func wait(_ value: () -> String?) async -> String? {
        for _ in 0..<500 {
            if let value = value() { return value }
            guard running || waitsForNext, staysAwake() || running, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return nil }
        }
        return nil
    }

    private func remember(_ fact: Any?) throws -> Server.Answer {
        guard let fact = (fact as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !fact.isEmpty, fact.count <= 300 else {
            throw ComputerAction.Invalid(message: "fact must be one sentence of at most 300 characters.")
        }
        let about = Prefs.about.value
        Prefs.about.set(about.isEmpty ? fact : about + "\n" + fact)
        return .text("Saved. The user can read and change it in Proxy's settings.")
    }

    private func news() -> [[String: Any]] {
        defer { additions = [] }
        return additions.map { ["type": "text", "text": "The user adds: \($0)"] }
    }

    /// Claude should never see or touch Proxy itself.
    private func leaveProxy() async throws {
        try await phone.connect()
        if UIApplication.shared.applicationState != .background { try await phone.perform(.home) }
    }

    private func screenshot(of region: CGRect? = nil) async throws -> [String: Any] {
        var image = try await phone.screenshot()
        if let region {
            let pixels = CGRect(x: region.minX * CGFloat(image.width), y: region.minY * CGFloat(image.height),
                                width: region.width * CGFloat(image.width), height: region.height * CGFloat(image.height)).integral
            guard let part = image.cropping(to: pixels) else { throw Failure("Nie udało się powiększyć fragmentu.") }
            image = part
        }
        // Half of the iPhone's resolution keeps text readable and saves the plan's limit; region has the rest.
        let scale = min(1, 1456 / CGFloat(max(image.width, image.height)))
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
        if region == nil { shot = (size, jpeg) }
        return ["type": "image", "mimeType": "image/jpeg", "data": jpeg.base64EncodedString()]
    }
}
