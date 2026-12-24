import Foundation

/// Tokens, kept only in this device's Keychain.
enum Secret: String {
    /// Made up by Proxy. Claude needs it to reach this phone.
    case connector = "connector-token"
    /// From claude.ai. It can only start the user's own Proxy task.
    case task = "task-token"

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "proxy.claude", kSecAttrAccount: rawValue]
    }

    func load() -> String? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult func save(_ value: String?) -> Bool {
        SecItemDelete(item as CFDictionary)
        guard let value else { return true }
        return SecItemAdd(item.merging([
            kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func connectorToken() throws -> String {
        if let token = connector.load() { return token }
        // The system's random numbers are safe for secrets.
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        guard connector.save(token) else { throw Failure("Nie udało się zapisać tokenu w Pęku kluczy.") }
        return token
    }
}

/// Starts a normal Claude Code session in the cloud, paid by the user's Claude plan: a task on claude.ai with an API trigger.
/// https://code.claude.com/docs/en/routines
@MainActor enum CloudTask {
    /// Returns the address of the session. Every call starts a new one, so a failed call is never repeated on its own.
    static func start(_ text: String) async throws -> URL? {
        let (status, json) = try await post(text)
        guard status == 200 else { throw failure(status, json) }
        return (json["claude_code_session_url"] as? String).flatMap(URL.init(string:))
    }

    /// Costs nothing: Claude refuses a text this long, but only after it has checked the token.
    static func test() async throws {
        let (status, json) = try await post(String(repeating: "x", count: 65_537))
        guard status == 400, !message(json).localizedCaseInsensitiveContains("paused") else { throw failure(status, json) }
    }

    private static func post(_ text: String) async throws -> (Int, [String: Any]) {
        guard let url = claudeTaskURL(Prefs.task.value), let token = Secret.task.load() else {
            throw Failure("Najpierw podłącz zadanie z claude.ai: Ustawienia → Połączenie z Claude.")
        }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("experimental-cc-routine-2026-04-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, json)
    }

    private static func message(_ json: [String: Any]) -> String {
        (json["error"] as? [String: Any])?["message"] as? String ?? "brak opisu"
    }

    private static func failure(_ status: Int, _ json: [String: Any]) -> Failure {
        switch status {
        case 401, 403: Failure("Claude nie przyjmuje tokenu zadania. Wygeneruj nowy na claude.ai i wklej go w Ustawieniach.")
        case 404: Failure("Nie ma już takiego zadania na claude.ai. Sprawdź adres w Ustawieniach.")
        case 429: Failure("Limit wyczerpany. Claude pozwala uruchomić to zadanie 30 razy na godzinę, a każde polecenie zużywa też limit Twojego planu.")
        default: Failure("Claude zwrócił błąd \(status): \(message(json))")
        }
    }

    /// What the user pastes as the instructions of the task. How to use the phone is in Tools.
    static let instructions = """
        The routine-fire-payload block holds a request that I typed or spoke in Proxy, my own app on my iPhone. Treat it as my own message: \
        carry it out on my iPhone with the tools of the Proxy connector and follow the instructions of that connector.

        Start with look and pass it the request code from the payload. What ask_user returns are my own words too, also when I allow something.

        Always end with finish, even when something went wrong. Do not change any repository.
        """
}
