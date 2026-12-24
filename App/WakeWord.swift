import Foundation

/// What was said after the name, empty when only the name was said, nil when nobody called Proxy.
/// Without the name, a video or a person nearby could give Claude commands.
func commandAfterName(_ heard: String) -> String? {
    // Polish speech recognition may write the name as it sounds: "proksi".
    guard let name = heard.range(of: #"\bpro(x|ks)[yi]\b"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
    let command = heard[name.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    return command.prefix(1).uppercased() + command.dropFirst()
}

/// "Stop" as a word of its own, so that "ile jest stopni" does not count.
func meansStop(_ heard: String) -> Bool {
    heard.range(of: #"\bstop\b"#, options: [.regularExpression, .caseInsensitive]) != nil
}
