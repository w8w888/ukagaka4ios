import Foundation
import Network
import Combine

/// An SSTP request (Sakura Script Transfer Protocol), the way programs and other ghosts talk to ghosts on a desktop:
/// `SEND SSTP/1.4`, `NOTIFY SSTP/1.1`, `COMMUNICATE SSTP/1.1`, `EXECUTE SSTP/1.0`, then `Name: value` lines.
struct SSTPRequest: Equatable {
    struct Header: Equatable {
        var name: String
        var value: String
    }

    /// SEND, NOTIFY, COMMUNICATE, EXECUTE, GIVE
    var method: String
    /// "SSTP/1.4"
    var version: String
    var headers: [Header]
    /// Came from a `ukagaka://` link, which any app or web page can open (SSTPRequest.init(link:)): it's limited more
    /// than a request from this device's programs (`harmless(_:fromLink:)`, `actsForTheUser`)
    var fromLink = false

    /// Reads a request; nil when it isn't one
    static func parse(_ text: String) -> SSTPRequest? {
        let lines = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[1].uppercased().hasPrefix("SSTP/") else { return nil }
        var headers = [Header]()
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers.append(Header(name: String(line[..<colon]).trimmingCharacters(in: .whitespaces),
                                  value: String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
        }
        return SSTPRequest(method: parts[0].uppercased(), version: parts[1].uppercased(), headers: headers)
    }

    /// The first header of that name (case doesn't matter)
    func value(_ name: String) -> String? { headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value }

    /// Reference0, Reference1, … in order
    var references: [String] {
        var found = [Int: String]()
        for header in headers where header.name.lowercased().hasPrefix("reference") {
            if let n = Int(header.name.dropFirst("reference".count)) { found[n] = header.value }
        }
        return (0..<(found.keys.max().map { $0 + 1 } ?? 0)).map { found[$0] ?? "" }
    }

    /// `IfGhost: names` / `Script: …` pairs: a script for each ghost named (its own or its main character's name,
    /// several joined with commas)
    var ghostScripts: [(names: [String], script: String)] {
        var out = [(names: [String], script: String)]()
        var pending: [String]?
        for header in headers {
            switch header.name.lowercased() {
            case "ifghost": pending = header.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            case "script" where pending != nil: out.append((pending!, header.value)); pending = nil
            default: break
            }
        }
        return out
    }

    /// The `Script` given for any ghost (one before any IfGhost)
    var plainScript: String? {
        for header in headers {
            switch header.name.lowercased() {
            case "ifghost": return nil
            case "script": return header.value
            default: continue
            }
        }
        return nil
    }

    /// A script as sent, without what an outsider mustn't do through a ghost: its network calls
    /// (\![execute,http-…], which also write to the ghost's folder). Links stay: they open only when tapped.
    /// From a link, also what changes or opens things without the user asking: switching or calling ghosts, changing
    /// shells, opening pages and boxes, and raising events in this ghost or others.
    static func harmless(_ script: String, fromLink: Bool = false) -> String {
        let commands = fromLink ? "execute|change|call|open|raise|raiseother|notifyother|timerraise|embed|notify" : "execute"
        guard let regex = try? NSRegularExpression(pattern: #"\\!\[\s*(?:"# + commands + #")\s*,(?:[^\]"]|"[^"]*")*\]"#, options: .caseInsensitive) else { return script }
        return regex.stringByReplacingMatches(in: script, range: NSRange(script.startIndex..., in: script), withTemplate: "")
    }

    /// Events a link mustn't raise: they'd act for the user, as if they'd picked a choice, followed a link, typed an
    /// answer or chosen something in the ghost's menu
    static func actsForTheUser(_ event: String) -> Bool {
        let event = event.lowercased()
        return ["onchoice", "onanchor", "onuserinput", "oninputbox", "onvanish", "onclose", "onghostchang", "onshellchang", "onkeypress", "onmouse"]
            .contains { event.hasPrefix($0) }
    }

    /// The text of a request as bytes come: UTF-8, else the `Charset` it names (Shift_JIS, as older senders use)
    static func decode(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(data: data, encoding: .shiftJIS)
    }
}

extension SSTPRequest {
    /// The link scheme that carries a request, for Shortcuts and other apps: `ukagaka://send?script=…`,
    /// `ukagaka://notify?event=OnHello&reference0=…`, `ukagaka://communicate?sentence=…`; each query item is a header
    /// (repeat IfGhost and Script for several ghosts)
    static let linkScheme = "ukagaka"

    /// A request from a link (see `linkScheme`); nil when it isn't one
    init?(link: URL) {
        guard link.scheme?.lowercased() == Self.linkScheme, let method = link.host()?.uppercased(),
              ["SEND", "NOTIFY", "COMMUNICATE", "EXECUTE"].contains(method),
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        self.init(method: method, version: "SSTP/1.4", headers: items.map { Header(name: $0.name, value: $0.value ?? "") }, fromLink: true)
    }
}

/// SSTP's answer: a status line, and for EXECUTE what was asked after a blank line
struct SSTPResponse: Equatable {
    var code: Int
    var body: String?

    static let ok = SSTPResponse(code: 200)
    static let noContent = SSTPResponse(code: 204)
    static let badRequest = SSTPResponse(code: 400)
    static let forbidden = SSTPResponse(code: 403)
    static let notFound = SSTPResponse(code: 404)
    static let notImplemented = SSTPResponse(code: 501)

    var text: String {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 501: "Not Implemented"][code] ?? "Error"
        var out = "SSTP/1.4 \(code) \(reason)\r\nCharset: UTF-8\r\n"
        if let body { out += "\r\n" + body + "\r\n" }
        return out + "\r\n"
    }
}

/// Requests from links (`SSTPRequest.linkScheme`), kept until the stage is open to take them
@MainActor
final class SSTPLinks: ObservableObject {
    static let shared = SSTPLinks()
    @Published var pending: [SSTPRequest] = []
}

/// Takes SSTP requests on this device's port 9801, as SSP does on a desktop, while the stage is open. Only this
/// device's own programs reach it (the loopback address): the app running on a Mac, the simulator, or tools on the
/// same device. Each connection is one request and its answer.
@MainActor
final class SSTPServer {
    static let port: NWEndpoint.Port = 9801

    private var listener: NWListener?
    private let handle: (SSTPRequest) async -> SSTPResponse

    init(handle: @escaping (SSTPRequest) async -> SSTPResponse) {
        self.handle = handle
    }

    var isRunning: Bool { listener != nil }

    func start() {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: Self.port)
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.serve(connection) }
        }
        // Another program has the port (SSP itself, on a Mac): there's no taking it
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed = state { Task { @MainActor in self?.stop() } }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(connection, after: Data())
    }

    /// Reads until the request's blank line (or the sender closes), then answers it
    private func receive(_ connection: NWConnection, after received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                var got = received
                if let data { got.append(data) }
                let ended = got.range(of: Data("\r\n\r\n".utf8)) != nil || complete || error != nil || got.count > 1024 * 1024
                guard ended else { self.receive(connection, after: got); return }
                let response: SSTPResponse
                if let text = SSTPRequest.decode(got), let request = SSTPRequest.parse(text) {
                    response = await self.handle(request)
                } else {
                    response = .badRequest
                }
                connection.send(content: Data(response.text.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }
}
