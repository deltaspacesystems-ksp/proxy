import SwiftUI

/// One user setting with its default, readable outside of views too.
struct Pref<Value: Sendable>: Sendable {
    let key: String
    let standard: Value

    var value: Value { UserDefaults.standard.object(forKey: key) as? Value ?? standard }
    func set(_ value: Value) { UserDefaults.standard.set(value, forKey: key) }
}

enum Prefs {
    /// Addresses of this phone on the internet and of the user's task on claude.ai. The tokens are in `Secret`.
    static let address = Pref(key: "address", standard: "")
    static let task = Pref(key: "task", standard: "")
    static let speaks = Pref(key: "speaks", standard: true)
    static let rate = Pref(key: "rate", standard: 0.5)
    /// Identifier of a system voice, empty for the default Polish one.
    static let voice = Pref(key: "voice", standard: "")
    static let about = Pref(key: "about", standard: "")
}

extension AppStorage {
    init(_ pref: Pref<String>) where Value == String { self.init(wrappedValue: pref.standard, pref.key) }
    init(_ pref: Pref<Bool>) where Value == Bool { self.init(wrappedValue: pref.standard, pref.key) }
    init(_ pref: Pref<Double>) where Value == Double { self.init(wrappedValue: pref.standard, pref.key) }
}
