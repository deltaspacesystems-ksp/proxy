import Foundation

/// This phone's own address on the internet, so Claude can reach Server without any other computer.
/// Tailscale's servers pass the traffic on but cannot read it: HTTPS ends here. https://tailscale.com/kb/1223/funnel
@MainActor
final class Tunnel {
    let server = Server()
    private var node: Int32?
    private var opening: Task<Void, Error>?
    private var closing: Task<Void, Never>?
    private var isOpen = false
    private static let folder = URL.applicationSupportDirectory.appending(path: "tailscale", directoryHint: .isDirectory)

    /// `visit` shows the user a page of Tailscale where they sign in or agree, and nil when it is done. Without it such a page is an error.
    func connect(visit: ((URL?) -> Void)? = nil) async throws {
        if isOpen { return }
        let task = opening ?? Task { try await open(visit) }
        opening = task
        do {
            try await task.value
        } catch {
            if opening == task { disconnect() }
            throw error
        }
    }

    func disconnect() {
        opening?.cancel()
        opening = nil
        isOpen = false
        server.close()
        guard let node else { return }
        self.node = nil
        closing = Task { try? await Self.run(node) { tailscale_close($0) } }
    }

    /// Forgets the sign-in. The device stays on the user's list at Tailscale.
    func forget() async {
        disconnect()
        await closing?.value
        try? FileManager.default.removeItem(at: Self.folder)
        Prefs.address.set("")
    }

    private func open(_ visit: ((URL?) -> Void)?) async throws {
        await closing?.value
        try await server.open(token: Secret.connectorToken())
        var folder = Self.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true // it holds the key of this device
        try folder.setResourceValues(values)

        let node = tailscale_new()
        self.node = node
        tailscale_set_dir(node, folder.path(percentEncoded: false))
        tailscale_set_hostname(node, "proxy")
        tailscale_set_logfd(node, -1)
        try await Self.run(node) { tailscale_start($0) }
        let address = try await register(node, visit)
        try await Self.run(node) { tailscale_enable_funnel_to_localhost_plaintext_http1($0, Int32(Server.port)) }
        Prefs.address.set(address.absoluteString)
        try await reach(address, within: visit == nil ? 40 : 900)
        isOpen = true
    }

    private func register(_ node: Int32, _ visit: ((URL?) -> Void)?) async throws -> URL {
        var shown: URL?, asked = false
        let end = Date.now + (visit == nil ? 30 : 900)
        while Date.now < end {
            let status = try await Self.status(node)
            var page: URL?
            switch status.BackendState {
            case "Running":
                let rights = status.me?.CapMap?.keys.map { $0 } ?? []
                if rights.contains("https"), rights.contains("funnel"), let domain = status.CertDomains?.first, let address = URL(string: "https://" + domain) {
                    visit?(nil)
                    return address
                }
                if shown != nil, !asked { visit?(nil) }
                if !asked { page = try await Self.consent(node) }
                asked = true
            case "NeedsLogin": page = URL(string: status.AuthURL)
            case "NeedsMachineAuth": throw Failure("Zatwierdź urządzenie „proxy” w panelu Tailscale i spróbuj ponownie.")
            default: break
            }
            if let page, page != shown {
                guard let visit else { throw Failure("Tailscale prosi o zalogowanie lub zgodę. Otwórz Ustawienia → Połączenie z Claude i stuknij „Włącz adres”.") }
                visit(page)
                shown = page
            }
            try await Task.sleep(for: .seconds(1))
        }
        throw Failure("Tailscale nie odpowiada. Sprawdź internet i spróbuj ponownie.")
    }

    /// Calls the address from the outside, which also makes Tailscale fetch its certificate.
    private func reach(_ address: URL, within seconds: Double) async throws {
        let end = Date.now + seconds
        while Date.now < end {
            let session = URLSession(configuration: .ephemeral)
            let answer = try? await session.data(for: URLRequest(url: address, timeoutInterval: 60)).0
            session.invalidateAndCancel()
            if answer == Data("Proxy".utf8) { return }
            try await Task.sleep(for: .seconds(2))
        }
        throw Failure("Adres jeszcze nie działa. Za pierwszym razem trwa to nawet 10 minut. Zostaw Proxy otwarte i spróbuj ponownie.")
    }

    // MARK: Tailscale's C library. Its calls block, so they stay off the main thread.

    private struct Status: Decodable {
        struct Device: Decodable { let CapMap: [String: Right?]? }
        struct Right: Decodable { init(from decoder: Decoder) {} }

        let BackendState: String
        let AuthURL: String
        let CertDomains: [String]?
        let me: Device?

        private enum CodingKeys: String, CodingKey { case BackendState, AuthURL, CertDomains, me = "Self" }
    }

    @concurrent private nonisolated static func run(_ node: Int32, _ work: @Sendable (Int32) -> Int32) async throws {
        try check(node, work(node))
    }

    private nonisolated static func check(_ node: Int32, _ result: Int32) throws {
        guard result != 0 else { return }
        var text = [CChar](repeating: 0, count: 512)
        tailscale_errmsg(node, &text, text.count)
        throw Failure("Tailscale: " + string(text))
    }

    private nonisolated static func string(_ text: [CChar]) -> String {
        String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    @concurrent private nonisolated static func status(_ node: Int32) async throws -> Status {
        var json: UnsafeMutablePointer<CChar>?
        try check(node, tailscale_status_json(node, &json))
        guard let json else { throw Failure("Tailscale nie podaje stanu.") }
        defer { free(json) }
        return try JSONDecoder().decode(Status.self, from: Data(bytes: json, count: strlen(json)))
    }

    /// The page where the user allows a public address with one tap, nil when that is already done.
    @concurrent private nonisolated static func consent(_ node: Int32) async throws -> URL? {
        var address = [CChar](repeating: 0, count: 64), proxy = [CChar](repeating: 0, count: 33), local = proxy
        try check(node, tailscale_loopback(node, &address, address.count, &proxy, &local))
        guard let url = URL(string: "http://\(string(address))/localapi/v0/query-feature?feature=funnel") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("localapi", forHTTPHeaderField: "Sec-Tailscale")
        request.setValue("Basic " + Data((":" + string(local)).utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return (json["URL"] as? String).flatMap(URL.init(string:))
    }
}
