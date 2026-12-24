import Foundation

/// One HTTP/1.1 request, checked before anything else sees it: the address is public.
struct HTTPRequest {
    struct Invalid: Error {}
    static let limit = 256 * 1024

    let method: String
    let path: String
    /// Names in lower case.
    private(set) var headers: [String: String] = [:]
    let body: Data

    /// Nil until all of it has arrived.
    init?(_ data: Data) throws {
        guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else {
            guard data.count <= 16 * 1024 else { throw Invalid() }
            return nil
        }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count == 3, start[2].hasPrefix("HTTP/1.") else { throw Invalid() }
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw Invalid() }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        // shortcut: no chunked bodies, add them if a Claude client ever sends one
        guard headers["transfer-encoding"] == nil, let length = Int(headers["content-length"] ?? "0"),
              (0...Self.limit).contains(length) else { throw Invalid() }
        guard data.endIndex - end.upperBound >= length else { return nil }
        method = String(start[0])
        path = String(start[1].prefix { $0 != "?" })
        body = Data(data[end.upperBound..<end.upperBound + length])
    }
}
