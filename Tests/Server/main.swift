// Runs App/Server.swift with a made-up phone, for Tests/connector.mjs.
import Foundation

let server = Server()
var running = 0
server.onCall = { call in
    switch call.name {
    case "look": return Server.Answer(content: [["type": "image", "mimeType": "image/jpeg", "data": String(repeating: "A", count: 400_000)]])
    case "act":
        running += 1
        try? await Task.sleep(for: .milliseconds(300))
        defer { running -= 1 }
        return .text("\(running) at once, \(call.session), \(call.input["note"] as? String ?? "")")
    case "ask_user":
        try? await Task.sleep(for: .seconds(12))
        return .failure("too late")
    default: return .text("ok")
    }
}
try await server.open(token: String(repeating: "t", count: 64))
try await server.open(token: String(repeating: "t", count: 64)) // opening again takes over the same port
try await Task.sleep(for: .seconds(90))
