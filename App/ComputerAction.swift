import CoreGraphics
import Foundation

/// One `computer_toolset_20260801` call translated to a touch screen.
/// Points and rectangles are fractions of the screenshot, in 0..<1.
enum ComputerAction: Equatable {
    case screenshot
    case zoom(CGRect)
    case tap(CGPoint, count: Int)
    case longPress(CGPoint)
    case swipe(from: CGPoint, to: CGPoint)
    case type([Keystroke])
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
    init(name: String, input: [String: Any], size: CGSize) throws {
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
        func text() throws -> String {
            guard let text = input["text"] as? String, !text.isEmpty else { throw Invalid(message: "text is required.") }
            return text
        }
        func noModifiers() throws {
            guard (input["text"] as? String ?? "").isEmpty else {
                throw Invalid(message: "This is a touch screen: modifier keys are not available here.")
            }
        }

        switch name {
        case "screenshot":
            self = .screenshot
        case "zoom":
            let invalid = Invalid(message: "region must be [x0, y0, x1, y1] inside the screenshot.")
            guard let region = input["region"] as? [Double], region.count == 4 else { throw invalid }
            let x0: Double = region[0] / width, x1: Double = region[2] / width
            let y0: Double = region[1] / height, y1: Double = region[3] / height
            guard x0 >= 0, x0 < x1, x1 <= 1 else { throw invalid }
            guard y0 >= 0, y0 < y1, y1 <= 1 else { throw invalid }
            self = .zoom(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        case "left_click", "double_click":
            try noModifiers()
            self = .tap(try point("coordinate"), count: name == "double_click" ? 2 : 1)
        case "right_click":
            try noModifiers()
            self = .longPress(try point("coordinate"))
        case "left_click_drag":
            try noModifiers()
            let from = try point("start_coordinate"), to = try point("coordinate")
            guard from != to else { throw Invalid(message: "The drag must end somewhere else than it starts.") }
            self = .swipe(from: from, to: to)
        case "scroll":
            try noModifiers()
            guard let amount = input["scroll_amount"] as? Double, amount > 0 else {
                throw Invalid(message: "scroll_amount must be a positive number.")
            }
            let at = input["coordinate"] == nil ? CGPoint(x: 0.5, y: 0.5) : try point("coordinate")
            let half = min(amount * 0.06, 0.6) / 2
            // Both ends stay away from the edges, where iOS reads a swipe as a system gesture.
            func centre(_ value: Double) -> Double { min(max(value, 0.1 + half), 0.9 - half) }
            let x = Double(at.x), y = Double(at.y)
            let top = CGPoint(x: x, y: centre(y) - half), bottom = CGPoint(x: x, y: centre(y) + half)
            let left = CGPoint(x: centre(x) - half, y: y), right = CGPoint(x: centre(x) + half, y: y)
            // The finger moves against the scroll direction.
            switch input["scroll_direction"] as? String {
            case "down": self = .swipe(from: bottom, to: top)
            case "up": self = .swipe(from: top, to: bottom)
            case "right": self = .swipe(from: right, to: left)
            case "left": self = .swipe(from: left, to: right)
            default: throw Invalid(message: "scroll_direction must be up, down, left or right.")
            }
        case "type":
            // Check everything first, so a bad character never leaves half of the text typed.
            self = .type(try text().map { (character: Character) throws -> Keystroke in
                guard let key = Self.keystroke(character) else {
                    throw Invalid(message: "Nothing was typed: \"\(character)\" is not available. Use ASCII and Polish letters only.")
                }
                return key
            })
        case "key":
            var parts = try text().split(separator: "+").map { $0.lowercased() }
            guard let key = parts.popLast() else { throw Invalid(message: "text must name a key.") }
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
        case "wait":
            guard let seconds = input["duration"] as? Double, seconds >= 0 else {
                throw Invalid(message: "duration must be a number of seconds.")
            }
            self = .wait(min(seconds, 30))
        default:
            throw Invalid(message: "\(name) is not available on this phone.")
        }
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
