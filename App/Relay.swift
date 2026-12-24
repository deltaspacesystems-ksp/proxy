import Foundation

/// The line to Claude. The user's own small server (relay/) passes Claude's tool calls to this phone.
@MainActor
final class Relay {
    struct Call {
        let name: String
        let input: [String: Any]
        /// Which conversation calls.
        let session: String
    }

    struct Answer {
        var content: [[String: Any]]
        var failed = false

        static func text(_ text: String) -> Answer { Answer(content: [["type": "text", "text": text]]) }
        static func failure(_ text: String) -> Answer { Answer(content: [["type": "text", "text": text]], failed: true) }
    }

    var onCall: (Call) async -> Answer = { _ in .failure("Proxy is not ready.") }
    private var line: Task<Void, Never>?
    private var current: Task<Void, Never>?
    private var isOpen = false
    private var problem: Failure?

    func connect() async throws {
        if isOpen { return }
        guard let address = relayURL(Prefs.relay.value) else {
            throw Failure("Wpisz adres przekaźnika: Ustawienia → Połączenie z Claude.")
        }
        let token = try Secret.relayToken()
        disconnect()
        line = Task { [weak self] in
            while !Task.isCancelled {
                await self?.serve(address, token)
                try? await Task.sleep(for: .seconds(2))
            }
        }
        for _ in 0..<75 where !isOpen && problem == nil { try await Task.sleep(for: .milliseconds(200)) }
        guard !isOpen else { return }
        defer { disconnect() }
        throw problem ?? Failure("Przekaźnik nie odpowiada. Sprawdź adres i internet.")
    }

    func disconnect() {
        line?.cancel(); line = nil
        isOpen = false; problem = nil
    }

    /// Stops the move that Claude is making right now.
    func interrupt() { current?.cancel() }

    private func serve(_ address: URL, _ token: String) async {
        guard var parts = URLComponents(url: address.appending(path: "phone"), resolvingAgainstBaseURL: false) else { return }
        parts.scheme = "wss"
        guard let url = parts.url else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let socket = URLSession.shared.webSocketTask(with: request)
        socket.resume()
        // Networks drop connections that stay silent for a minute.
        let beat = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                try? await socket.send(.string("ping"))
            }
        }
        await withTaskCancellationHandler {
            do {
                while !Task.isCancelled {
                    guard case .string(let text) = try await socket.receive() else { continue }
                    if text == "hello" { isOpen = true; problem = nil } else if text != "pong" { take(text, socket) }
                }
            } catch {
                guard !Task.isCancelled else { return }
                isOpen = false
                problem = (socket.response as? HTTPURLResponse)?.statusCode == 401
                    ? Failure("Ten przekaźnik należy już do innej kopii Proxy. Usuń na serwerze plik owner i uruchom przekaźnik od nowa.")
                    : Failure("Nie mogę połączyć się z przekaźnikiem. Sprawdź adres i internet.")
            }
        } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
        beat.cancel()
        socket.cancel()
    }

    /// One call at a time, in the order they came.
    private func take(_ text: String, _ socket: URLSessionWebSocketTask) {
        current = Task { [previous = current] in
            await previous?.value
            guard let raw = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
                  let id = raw["id"] as? String, let name = raw["name"] as? String else { return }
            let call = Call(name: name, input: raw["input"] as? [String: Any] ?? [:], session: raw["session"] as? String ?? "")
            let answer = await onCall(call)
            let body: [String: Any] = ["id": id, "result": ["content": answer.content, "isError": answer.failed] as [String: Any]]
            guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
            let reply = String(decoding: data, as: UTF8.self)
            Task { try? await socket.send(.string(reply)) } // its own task, because an interrupted move still owes an answer
        }
    }
}
