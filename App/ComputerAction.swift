import CoreGraphics
import Foundation

/// One action from relay/tools.js, checked and translated to a touch screen.
/// Points are fractions of the screenshot, in 0..<1.
enum ComputerAction: Equatable, Codable {
    case tap(CGPoint, count: Int)
    case longPress(CGPoint)
    case swipe(from: CGPoint, to: CGPoint)
    case type(String)
    case key(String, modifiers: Set<String>, count: Int)
    case home
    case wait(Double)

    /// The message goes back to Claude, so it says how to fix the call.
    struct Invalid: Error, Equatable { let message: String }

    /// A key on the Polish Pro layout: Polish letters are Option plus a base letter.
    struct Keystroke: Equatable {
        let base: Character
        let option: Bool
    }

    /// `size` is the pixel size of the full screenshots sent to Claude.
    init(_ input: [String: Any], size: CGSize) throws {
        let width = Double(size.width), height = Double(size.height)
        func point(_ field: String) throws -> CGPoint {
            guard let raw = input[field] as? [Double], raw.count == 2 else {
                throw Invalid(message: "\(field) must be [x, y].")
            }
            guard (0..<width).contains(raw[0]), (0..<height).contains(raw[1]) else {
                throw Invalid(message: "\(field) \(raw) is outside the \(Int(width))x\(Int(height)) screenshot.")
            }
            return CGPoint(x: raw[0] / width, y: raw[1] / height)
        }

        let name = input["action"] as? String ?? ""
        switch name {
        case "tap", "double_tap":
            self = .tap(try point("at"), count: name == "tap" ? 1 : 2)
        case "long_press":
            self = .longPress(try point("at"))
        case "swipe":
            let from = try point("from"), to = try point("to")
            guard from != to else { throw Invalid(message: "The swipe must end somewhere else than it starts.") }
            self = .swipe(from: from, to: to)
        case "scroll":
            guard let amount = input["amount"] as? Double, amount > 0 else {
                throw Invalid(message: "amount must be a positive number.")
            }
            let at = input["at"] == nil ? CGPoint(x: 0.5, y: 0.5) : try point("at")
            let half = min(amount * 0.06, 0.6) / 2
            // Both ends stay away from the edges, where iOS reads a swipe as a system gesture.
            func centre(_ value: Double) -> Double { min(max(value, 0.1 + half), 0.9 - half) }
            let x = Double(at.x), y = Double(at.y)
            let top = CGPoint(x: x, y: centre(y) - half), bottom = CGPoint(x: x, y: centre(y) + half)
            let left = CGPoint(x: centre(x) - half, y: y), right = CGPoint(x: centre(x) + half, y: y)
            // The finger moves against the scroll direction.
            switch input["direction"] as? String {
            case "down": self = .swipe(from: bottom, to: top)
            case "up": self = .swipe(from: top, to: bottom)
            case "right": self = .swipe(from: right, to: left)
            case "left": self = .swipe(from: left, to: right)
            default: throw Invalid(message: "direction must be up, down, left or right.")
            }
        case "type":
            // Check everything first, so a bad character never leaves half of the text typed.
            guard let text = input["text"] as? String, !text.isEmpty else { throw Invalid(message: "text is required.") }
            if let character = text.first(where: { Self.keystroke($0) == nil }) {
                throw Invalid(message: "Nothing was typed: \"\(character)\" is not available. Use ASCII and Polish letters only.")
            }
            self = .type(text)
        case "key":
            var parts = (input["key"] as? String ?? "").split(separator: "+").map { $0.lowercased() }
            guard let key = parts.popLast() else { throw Invalid(message: "key must name a key.") }
            let modifiers = try Set(parts.map { (part: String) throws -> String in
                switch part {
                case "cmd", "command", "super", "meta": return "command"
                case "ctrl", "control": return "control"
                case "alt", "option": return "option"
                case "shift": return "shift"
                default: throw Invalid(message: "Unknown modifier \(part).")
                }
            })
            if key == "home", modifiers.isEmpty { self = .home; return }
            guard Self.namedKeys.contains(key) || (key.count == 1 && Self.keystroke(Character(key))?.option == false) else {
                throw Invalid(message: "Unknown key \(key).")
            }
            self = .key(key, modifiers: modifiers, count: min(max(input["repeat"] as? Int ?? 1, 1), 100))
        case "home":
            self = .home
        case "wait":
            guard let seconds = input["seconds"] as? Double, seconds >= 0 else {
                throw Invalid(message: "seconds must be a number.")
            }
            self = .wait(min(seconds, 30))
        default:
            throw Invalid(message: "There is no action \"\(name)\".")
        }
    }

    /// A part of the screenshot, as fractions.
    static func region(_ raw: Any, size: CGSize) throws -> CGRect {
        guard let raw = raw as? [Double], raw.count == 4, raw[0] >= 0, raw[1] >= 0, raw[0] < raw[2], raw[1] < raw[3],
              raw[2] <= Double(size.width), raw[3] <= Double(size.height) else {
            throw Invalid(message: "region must be [left, top, right, bottom] inside the \(Int(size.width))x\(Int(size.height)) screenshot.")
        }
        return CGRect(x: raw[0] / Double(size.width), y: raw[1] / Double(size.height),
                      width: (raw[2] - raw[0]) / Double(size.width), height: (raw[3] - raw[1]) / Double(size.height))
    }

    static let namedKeys: Set<String> = [
        "return", "enter", "backspace", "delete", "tab", "escape", "space", "up", "down", "left", "right"
    ]

    /// Nil when the phone's keyboard cannot produce the character.
    static func keystroke(_ character: Character) -> Keystroke? {
        let polish: [Character: Character] = ["ą": "a", "ć": "c", "ę": "e", "ł": "l", "ń": "n", "ó": "o", "ś": "s", "ź": "x", "ż": "z"]
        if let base = polish[character] { return Keystroke(base: base, option: true) }
        if let lower = character.lowercased().first, let base = polish[lower] {
            return Keystroke(base: Character(base.uppercased()), option: true)
        }
        guard character == "\n" || character == "\t" || (character.asciiValue.map { (32...126).contains($0) } ?? false) else { return nil }
        return Keystroke(base: character, option: false)
    }
}
