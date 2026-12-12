import Foundation
import os
import ShioriEngines

/// The network for ghosts, in the app only: the widget keeps them off it (its plugins aren't registered there, and it
/// ignores \![execute,http-…]). SSP's `\![execute,http-get|http-post|http-head,…]` and the `httpc.dll` plugin (Toxic
/// Waltz's horoscopes and version checks).
enum StageNetwork {
    static let timeout: TimeInterval = 20

    /// A page as text: UTF-8, else Shift_JIS or EUC-JP (older Japanese pages), else Latin-1
    static func text(_ data: Data) -> String {
        for encoding: String.Encoding in [.utf8, .shiftJIS, .japaneseEUC] {
            if let text = String(data: data, encoding: encoding) { return text }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// What's between `start` and `end` in `text` (either empty for the beginning or the end); empty if `start` isn't there
    static func cut(_ text: String, from start: String?, to end: String?) -> String {
        var rest = Substring(text)
        if let start, !start.isEmpty {
            guard let found = rest.range(of: start) else { return "" }
            rest = rest[found.upperBound...]
        }
        if let end, !end.isEmpty, let found = rest.range(of: end) { rest = rest[..<found.lowerBound] }
        return String(rest)
    }

    /// Fetches while the caller waits (a plugin answering its engine, on the engine's own thread), up to `timeout`
    static func fetchNow(_ request: URLRequest) -> (data: Data, response: HTTPURLResponse)? {
        let done = DispatchSemaphore(value: 0)
        // Written on the session's queue, read here: only under the lock
        let result = OSAllocatedUnfairLock<(Data, HTTPURLResponse)?>(initialState: nil)
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let data, let response = response as? HTTPURLResponse { result.withLock { $0 = (data, response) } }
            done.signal()
        }
        task.resume()
        if done.wait(timeout: .now() + timeout) == .timedOut { task.cancel() }
        return result.withLock { $0 }
    }

    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("Ukagaka Widget", forHTTPHeaderField: "User-Agent")
        return request
    }

    // MARK: httpc.dll

    /// `httpc URL [start end]`: the page (or the part between the two markers). `httpc bg ID URL [start end]`: the same
    /// in the background, then the ghost gets OnHttpcNotify (Reference0 the ID, 1 the address, 2 what was found).
    static let httpc: SaoriBuiltins.Plugin = { arguments in
        var args = arguments
        let background = args.first?.lowercased() == "bg"
        if background { args.removeFirst() }
        let id = background && !args.isEmpty ? args.removeFirst() : ""
        guard let address = args.first, let url = URL(string: address), url.scheme == "http" || url.scheme == "https" else { return nil }
        let start = args.count > 1 ? args[1] : nil, end = args.count > 2 ? args[2] : nil
        guard background else {
            guard let (data, _) = fetchNow(request(url)) else { return nil }
            return (cut(text(data), from: start, to: end), [])
        }
        guard let ghost = SaoriBuiltins.callingGhost else { return nil }
        Task.detached {
            let found = (try? await URLSession.shared.data(for: request(url))).map { cut(text($0.0), from: start, to: end) } ?? ""
            SaoriBuiltins.post(to: ghost, event: "OnHttpcNotify", references: [id, address, found])
        }
        return ("", [])
    }

    // MARK: \![execute,http-…]

    /// What a ghost asked for with \![execute,http-get|http-post|http-head,URL,(parameter),--options…]
    struct Execution: Equatable {
        /// http-get, http-post, http-head
        var command: String
        var url: URL
        var parameter: String?
        /// --async=ID: an ID starting with On is the event itself
        var id: String
        /// --file=name, saved in the ghost's var folder
        var file: String

        init?(_ command: String, _ arguments: [String]) {
            guard let address = arguments.first, let url = URL(string: address), url.scheme == "http" || url.scheme == "https" else { return nil }
            self.command = command.lowercased()
            self.url = url
            let rest = arguments.dropFirst()
            parameter = rest.first { !$0.hasPrefix("--") && !$0.isEmpty }
            func option(_ name: String) -> String? {
                rest.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) }
            }
            id = option("async") ?? ""
            let name = option("file") ?? url.lastPathComponent
            file = name.isEmpty || name == "/" ? "index.html" : (name as NSString).lastPathComponent
        }

        /// The request to send: a get's parameter goes on the address, a post's in the body (form-encoded)
        var request: URLRequest {
            var target = url
            if command == "http-get", let parameter, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.percentEncodedQuery = [parts.percentEncodedQuery, Self.encoded(parameter)].compactMap { $0 }.joined(separator: "&")
                target = parts.url ?? url
            }
            var request = StageNetwork.request(target)
            switch command {
            case "http-post":
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                request.httpBody = Data(Self.encoded(parameter ?? "").utf8)
            case "http-head":
                request.httpMethod = "HEAD"
            default:
                break
            }
            return request
        }

        /// key=value&… with the values percent-encoded (spaces too)
        static func encoded(_ parameter: String) -> String {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=")
            return parameter.split(separator: "&", omittingEmptySubsequences: false).map { pair in
                pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    .map { String($0).addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0) }.joined(separator: "=")
            }.joined(separator: "&")
        }

        /// The event when it's done: OnExecuteHTTPComplete / OnExecuteHTTPFailure, or the ID's own (ID / IDFailure)
        func event(succeeded: Bool) -> String {
            id.hasPrefix("On") ? id + (succeeded ? "" : "Failure") : succeeded ? "OnExecuteHTTPComplete" : "OnExecuteHTTPFailure"
        }
    }

    /// Carries out an execution for the ghost whose files are in `master`: the answer is saved in its var folder, and the
    /// event (with its references) is returned for the ghost. Complete: Reference0 the command, 1 the address, 2 the file
    /// (under var), 3 the ID, 4 the text (up to 64 KB), 5 the cookies. Failure: 0 the command, 1 the address, 2 why, 3 the ID.
    static func execute(_ execution: Execution, master: URL) async -> (event: String, references: [String]) {
        let address = execution.url.absoluteString
        do {
            let (data, response) = try await URLSession.shared.data(for: execution.request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<400).contains(status) else {
                return (execution.event(succeeded: false), [execution.command, address, String(status), execution.id])
            }
            let folder = master.appendingPathComponent("var")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(execution.file))
            let cookies = ((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Set-Cookie")) ?? ""
            let body = data.count <= 64 * 1024 ? text(data) : ""
            return (execution.event(succeeded: true), [execution.command, address, "var/" + execution.file, execution.id, body, cookies])
        } catch {
            let reason = (error as? URLError)?.code == .timedOut ? "timeout" : "network"
            return (execution.event(succeeded: false), [execution.command, address, reason, execution.id])
        }
    }
}
