import Foundation

/// Small JSON files in the app's own folder.
enum Store {
    private static func file(_ name: String) throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "\(name).json")
    }

    static func load<Value: Decodable>(_ name: String) -> Value? {
        guard let data = try? Data(contentsOf: file(name)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    static func save(_ value: some Encodable, as name: String) {
        try? JSONEncoder().encode(value).write(to: file(name), options: .atomic)
    }
}
