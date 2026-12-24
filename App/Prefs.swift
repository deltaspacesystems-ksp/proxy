import SwiftUI

/// One user setting with its default, readable outside of views too.
struct Pref<Value: Sendable>: Sendable {
    let key: String
    let standard: Value

    var value: Value { UserDefaults.standard.object(forKey: key) as? Value ?? standard }
    func set(_ value: Value) { UserDefaults.standard.set(value, forKey: key) }
}

enum Prefs {
    static let opus = "claude-opus-5-6", sonnet = "claude-sonnet-5-6"

    static let model = Pref(key: "model", standard: opus)
    static let web = Pref(key: "web", standard: true)
    /// Dollars for one request, 0 for no limit.
    static let limit = Pref(key: "limit", standard: 1.0)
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

/// Estimated dollars per calendar month.
enum Spending {
    private static let key = "spent"
    private static var month: String { Date.now.formatted(.iso8601.year().month()) }

    static var thisMonth: Double { UserDefaults.standard.dictionary(forKey: key)?[month] as? Double ?? 0 }

    static func add(_ dollars: Double) {
        var months = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        months[month] = thisMonth + dollars
        UserDefaults.standard.set(months, forKey: key)
    }
}

extension Double {
    var dollars: String {
        self > 0 && self < 0.01 ? "< 0,01 $" : formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "pl_PL"))) + " $"
    }
}
