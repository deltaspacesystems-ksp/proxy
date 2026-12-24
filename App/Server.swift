import CryptoKit
import Foundation
import Network

/// The connector that Claude calls: an MCP server on this phone (https://modelcontextprotocol.io, Streamable HTTP).
/// It listens only inside the phone. Tunnel makes it reachable, and the token decides who may use it.
@MainActor
final class Server {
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

    static let port: UInt16 = 48787
    var onCall: @MainActor (Call) async -> Answer = { _ in .failure("Proxy is not ready.") }
    private var listener: NWListener?
    private var current: Task<Void, Never>?
    private var clients = 0
    private var secret = Data()

    func open(token: String) async throws {
        close()
        secret = Self.hash(token)
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in await self?.serve(connection) }
        }
        let (states, news) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { news.yield($0) }
        listener.start(queue: .main)
        for await state in states {
            switch state {
            case .ready: return
            case .failed(let error), .waiting(let error): throw error
            case .cancelled: throw CancellationError()
            default: continue
            }
        }
        throw CancellationError()
    }

    func close() {
        listener?.cancel()
        listener = nil
    }

    /// Stops the move that Claude is making right now.
    func interrupt() { current?.cancel() }

    // MARK: HTTP

    // shortcut: every request gets its own connection, keep them open if the handshakes ever make Claude feel slow
    private func serve(_ connection: NWConnection) async {
        guard clients < 32 else { return connection.cancel() }
        clients += 1
        defer { clients -= 1 }
        connection.start(queue: .main)
        let limit = Task {
            try await Task.sleep(for: .seconds(20))
            connection.cancel()
        }
        var data = Data(), request: HTTPRequest?
        do {
            while request == nil {
                guard data.count <= HTTPRequest.limit + 16 * 1024, let more = try await connection.next() else { throw HTTPRequest.Invalid() }
                data += more
                request = try HTTPRequest(data)
            }
        } catch {
            limit.cancel()
            return connection.cancel()
        }
        limit.cancel()
        if let request { await answer(request, connection) }
        connection.cancel()
    }

    private func answer(_ request: HTTPRequest, _ connection: NWConnection) async {
        switch request.path {
        case "/": await connection.reply("200 OK", type: "text/plain", Data("Proxy".utf8))
        case "/mcp" where !isAllowed(request): await connection.reply("401 Unauthorized")
        case "/mcp" where request.method != "POST": await connection.reply("405 Method Not Allowed", more: ["Allow": "POST"])
        case "/mcp": await answerClaude(request, connection)
        default: await connection.reply("404 Not Found")
        }
    }

    /// Comparing hashes takes the same time for every wrong token.
    private func isAllowed(_ request: HTTPRequest) -> Bool {
        guard let header = request.headers["authorization"], header.hasPrefix("Bearer ") else { return false }
        return Self.hash(String(header.dropFirst(7))) == secret
    }

    private static func hash(_ token: String) -> Data { Data(SHA256.hash(data: Data(token.utf8))) }

    // MARK: MCP

    private static let versions = ["2025-11-25", "2025-06-18", "2025-03-26"]

    private func answerClaude(_ request: HTTPRequest, _ connection: NWConnection) async {
        guard let message = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any],
              let method = message["method"] as? String else { return await connection.reply("400 Bad Request") }
        guard let id = message["id"] else { return await connection.reply("202 Accepted") }
        let params = message["params"] as? [String: Any] ?? [:]

        func body(_ key: String, _ value: [String: Any]) -> Data {
            (try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, key: value])) ?? Data()
        }
        func reply(_ key: String, _ value: [String: Any], more: [String: String] = [:]) async {
            await connection.reply("200 OK", type: "application/json", body(key, value), more: more)
        }

        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            await reply("result", [
                "protocolVersion": Self.versions.contains(asked) ? asked : Self.versions[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "proxy", "title": "Proxy", "version": "1.0.0"],
                "instructions": Tools.instructions
            ], more: ["Mcp-Session-Id": UUID().uuidString]) // tells apart which conversation calls
        case "ping": await reply("result", [:])
        case "tools/list": await reply("result", ["tools": Tools.list])
        case "tools/call":
            guard let name = params["name"] as? String, Tools.list.contains(where: { $0["name"] as? String == name }) else {
                return await reply("error", ["code": -32602, "message": "Unknown tool"])
            }
            let call = Call(name: name, input: params["arguments"] as? [String: Any] ?? [:], session: request.headers["mcp-session-id"] ?? "")
            await connection.write(Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8))
            // Waiting for the user takes minutes, and a silent connection would be closed on the way.
            let beat = Task {
                while (try? await Task.sleep(for: .seconds(10))) != nil { await connection.write(Data(": waiting\n\n".utf8)) }
            }
            // One call at a time, in the order they came.
            let work = Task { [previous = current] in
                await previous?.value
                let answer = await onCall(call)
                beat.cancel()
                let event = body("result", ["content": answer.content, "isError": answer.failed])
                await connection.write(Data("event: message\ndata: ".utf8) + event + Data("\n\n".utf8), isLast: true)
            }
            current = work
            await work.value
        default: await reply("error", ["code": -32601, "message": "Method not found"])
        }
    }
}

private extension NWConnection {
    /// Nil at the end.
    func next() async throws -> Data? {
        try await withCheckedThrowingContinuation { done in
            receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, error in
                if let data, !data.isEmpty { done.resume(returning: data) } else if let error { done.resume(throwing: error) } else { done.resume(returning: nil) }
            }
        }
    }

    func write(_ data: Data, isLast: Bool = false) async {
        await withCheckedContinuation { done in
            send(content: data, contentContext: isLast ? .finalMessage : .defaultMessage, isComplete: true,
                 completion: .contentProcessed { _ in done.resume() })
        }
    }

    func reply(_ status: String, type: String = "text/plain", _ body: Data = Data(), more: [String: String] = [:]) async {
        let headers = ["Content-Type": type, "Content-Length": "\(body.count)", "Cache-Control": "no-store", "Connection": "close"].merging(more) { $1 }
        let head = "HTTP/1.1 \(status)\r\n" + headers.map { "\($0): \($1)\r\n" }.joined() + "\r\n"
        await write(Data(head.utf8) + body, isLast: true)
    }
}
