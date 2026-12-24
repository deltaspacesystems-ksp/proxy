import Foundation

/// A page Claude found on the web. Anthropic requires showing these with the answer.
struct Source: Codable, Hashable {
    let title: String
    let url: URL
}

/// What the app needs from one response of the Claude API.
struct Reply {
    let stop: String?
    let blocks: [[String: Any]]
    let cost: Double

    init(_ json: [String: Any], model: String) {
        stop = json["stop_reason"] as? String
        blocks = json["content"] as? [[String: Any]] ?? []
        cost = Self.cost(json["usage"] as? [String: Any] ?? [:], model: model)
    }

    var calls: [[String: Any]] { blocks.filter { $0["type"] as? String == "tool_use" } }

    /// What Claude says it is doing. Newer models write it in thinking blocks, older ones as text.
    var note: String? {
        let words = blocks.compactMap { ($0["thinking"] ?? $0["text"]) as? String }.joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    /// The answer: only the text after the last tool or search. Citations split sentences into blocks, so nothing goes between them.
    var text: String {
        blocks.reversed().prefix { $0["type"] as? String == "text" }.reversed()
            .compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var sources: [Source] {
        blocks.flatMap { $0["citations"] as? [[String: Any]] ?? [] }.compactMap { citation in
            guard let link = citation["url"] as? String, let url = URL(string: link), url.scheme == "https" || url.scheme == "http" else { return nil }
            return Source(title: citation["title"] as? String ?? url.host() ?? link, url: url)
        }
    }

    /// Dollars at Anthropic's list prices of December 2026.
    // shortcut: an answer from a fallback model is counted at the price of the chosen model, read usage per attempt if exact bills matter
    static func cost(_ usage: [String: Any], model: String) -> Double {
        func count(_ field: String, in usage: [String: Any]) -> Double { usage[field] as? Double ?? 0 }
        let input = model.contains("opus") ? 4.0 : 2.0 // per million tokens; output costs 5 times as much for both
        let tokens = count("input_tokens", in: usage) + 1.25 * count("cache_creation_input_tokens", in: usage)
            + 0.05 * count("cache_read_input_tokens", in: usage) + 5 * count("output_tokens", in: usage)
        return tokens * input / 1_000_000 + 0.01 * count("web_search_requests", in: usage["server_tool_use"] as? [String: Any] ?? [:])
    }
}
