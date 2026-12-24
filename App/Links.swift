import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Only Claude's own address, so that the token never goes anywhere else.
func claudeTaskURL(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.wholeMatch(of: #/https://api\.anthropic\.com/v1/claude_code/routines/[A-Za-z0-9_-]+/fire/#) != nil else { return nil }
    return URL(string: text)
}
