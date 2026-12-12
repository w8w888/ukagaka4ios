import Foundation

/// The charsets SHIORI messages travel in (the `Charset:` header)
public enum ShioriCharset: String, Sendable, Codable {
    case utf8 = "UTF-8"
    case shiftJIS = "Shift_JIS"

    init?(name: String) {
        switch name.lowercased().replacingOccurrences(of: "-", with: "_") {
        case "utf_8", "utf8": self = .utf8
        case "shift_jis", "sjis", "cp932", "windows_31j", "ms932", "x_sjis", "default": self = .shiftJIS
        default: return nil
        }
    }

    /// Shift_JIS as Windows writes it (CP932), so its extra characters (①, ㈱, NEC and IBM kanji) survive
    var encoding: String.Encoding {
        switch self {
        case .utf8: return .utf8
        case .shiftJIS:
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
        }
    }
}

/// A SHIORI/3.0 request: `GET` for an event the ghost may answer with a script, `NOTIFY` for information it
/// only takes note of
public struct ShioriRequest: Sendable, Equatable {
    public enum Method: String, Sendable { case get = "GET", notify = "NOTIFY" }

    public var method: Method
    public var id: String
    public var references: [String]
    /// Headers besides the standard ones (Charset, Sender, SecurityLevel, ID, References)
    public var headers: [(String, String)] = []

    public init(_ method: Method = .get, id: String, references: [String] = []) {
        self.method = method
        self.id = id
        self.references = references
    }

    public static func == (a: ShioriRequest, b: ShioriRequest) -> Bool {
        a.method == b.method && a.id == b.id && a.references == b.references
            && a.headers.map { [$0.0, $0.1] } == b.headers.map { [$0.0, $0.1] }
    }

    /// The request as the engine reads it. Header values can't hold line breaks, so any are replaced with spaces.
    public func encoded(charset: ShioriCharset, sender: String) -> Data {
        func clean(_ value: String) -> String {
            value.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
        }
        var lines = ["\(method.rawValue) SHIORI/3.0", "Charset: \(charset.rawValue)", "Sender: \(clean(sender))",
                     "SecurityLevel: local", "ID: \(clean(id))"]
        for (key, value) in headers { lines.append("\(key): \(clean(value))") }
        for (i, reference) in references.enumerated() { lines.append("Reference\(i): \(clean(reference))") }
        let text = lines.joined(separator: "\r\n") + "\r\n\r\n"
        return text.data(using: charset.encoding, allowLossyConversion: true) ?? Data(text.utf8)
    }
}

/// A SHIORI/3.0 response
public struct ShioriResponse: Sendable, Equatable {
    /// 200 with a script, 204 with nothing to say, 400/500 for errors
    public var status: Int
    public var headers: [String: String]

    public init(status: Int, headers: [String: String] = [:]) {
        self.status = status
        self.headers = headers
    }

    /// The script the ghost answered with, if any
    public var value: String? {
        guard status == 200, let value = headers["Value"], !value.isEmpty else { return nil }
        return value
    }

    public subscript(header: String) -> String? { headers[header] }

    /// Reads the engine's raw response. The charset is the response's own `Charset:` header, else the one the request
    /// was sent in; text that isn't valid in it is tried as UTF-8, then Shift_JIS. Nil if it isn't SHIORI/3.0.
    public init?(_ data: Data, assuming fallback: ShioriCharset) {
        // Every header name is ASCII, so Latin-1 (which reads any byte) finds Charset before the real decoding
        let latin = String(data: data, encoding: .isoLatin1) ?? ""
        var charset = fallback
        if let range = latin.range(of: "\r\nCharset: "),
           let end = latin[range.upperBound...].firstIndex(where: { $0 == "\r" || $0 == "\n" }),
           let declared = ShioriCharset(name: String(latin[range.upperBound..<end]).trimmingCharacters(in: .whitespaces)) {
            charset = declared
        }
        guard let text = String(data: data, encoding: charset.encoding)
                ?? String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: ShioriCharset.shiftJIS.encoding) else { return nil }
        var lines = text.components(separatedBy: "\r\n")
        if lines.count == 1 { lines = text.components(separatedBy: "\n") }
        // "SHIORI/3.0 200 OK"
        let statusLine = lines.removeFirst().split(separator: " ")
        guard statusLine.count >= 2, statusLine[0].hasPrefix("SHIORI/3"), let status = Int(statusLine[1]) else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.range(of: ": ") else { continue }
            headers[String(line[..<colon.lowerBound])] = String(line[colon.upperBound...])
        }
        self.init(status: status, headers: headers)
    }
}
