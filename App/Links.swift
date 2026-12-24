import Foundation

/// The relay's address as the user may paste it: with or without https, a slash or a path.
func relayURL(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let parts = URLComponents(string: text.contains("://") ? text : "https://" + text),
          parts.scheme == "https", let host = parts.host, host.contains("."), parts.port == nil, parts.user == nil else { return nil }
    return URL(string: "https://" + host.lowercased())
}

/// Only Claude's own address, so that the token never goes anywhere else.
func claudeTaskURL(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.wholeMatch(of: #/https://api\.anthropic\.com/v1/claude_code/routines/[A-Za-z0-9_-]+/fire/#) != nil else { return nil }
    return URL(string: text)
}
