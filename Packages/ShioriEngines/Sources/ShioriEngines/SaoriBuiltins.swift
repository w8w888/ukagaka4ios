import Foundation
import CSaori

/// Plugins (SAORI) the app has its own versions of. iOS can't load a ghost's plugin DLLs, so before an engine tries
/// to, it asks here (CSaori) by the file's name; a plugin registered here answers its requests instead. Others still
/// fail to load, as on a desktop missing them. Built in: `saori_cpuid.dll` (the system's name and version, the
/// device), `gomi.dll` (the Recycle Bin, which iOS doesn't have: always empty). The app can add more (`register`).
public enum SaoriBuiltins {
    /// A plugin's answer to its arguments: its result and any further values, or nil for none (204 No Content)
    public typealias Plugin = @Sendable (_ arguments: [String]) -> (result: String, values: [String])?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var plugins: [String: Plugin] = [:]
    nonisolated(unsafe) private static var installed = false

    /// Adds (or replaces) a plugin, by its file's name ("textcopy.dll"; case doesn't matter)
    public static func register(_ file: String, _ plugin: @escaping Plugin) {
        installIfNeeded()
        lock.withLock { plugins[file.lowercased()] = plugin }
    }

    // MARK: Which ghost is asking

    private static let ghostKey = "SaoriBuiltins.ghost"

    /// The ghost (its ghost/master folder) whose engine is running on this thread, while the host has it answer: a
    /// plugin that answers later (in the background) tells that ghost (`post`)
    public static var callingGhost: URL? { Thread.current.threadDictionary[ghostKey] as? URL }

    /// Runs `body` (the host loading the ghost or asking it something) with `ghost` as the one calling plugins
    static func calling<T>(from ghost: URL, _ body: () -> T) -> T {
        let previous = Thread.current.threadDictionary[ghostKey]
        Thread.current.threadDictionary[ghostKey] = ghost
        defer { Thread.current.threadDictionary[ghostKey] = previous }
        return body()
    }

    /// Where a plugin's later news goes: the app passes it to the ghost (an event it answers), when it's out
    nonisolated(unsafe) public static var onEvent: (@Sendable (_ ghost: URL, _ event: String, _ references: [String]) -> Void)?

    /// A plugin's news for a ghost that called it earlier (httpc's OnHttpcNotify)
    public static func post(to ghost: URL, event: String, references: [String]) {
        onEvent?(ghost, event, references)
    }

    /// Whether a plugin of that file name is built in
    public static func has(_ file: String) -> Bool {
        installIfNeeded()
        return lock.withLock { plugins[file.lowercased()] != nil }
    }

    /// Hands the engines the function that answers, and adds the plugins built in; once
    static func installIfNeeded() {
        let first = lock.withLock { () -> Bool in
            guard !installed else { return false }
            installed = true
            plugins["saori_cpuid.dll"] = cpuid
            plugins["gomi.dll"] = { _ in ("0", []) }
            return true
        }
        guard first else { return }
        ukagaka_saori_set { name, request in
            guard let name else { return nil }
            // Kawari and older ghosts send Shift_JIS
            let text = request.map { String(validatingCString: $0) ?? String(data: Data(bytes: $0, count: strlen($0)), encoding: .shiftJIS) ?? String(cString: $0) }
            let reply = SaoriBuiltins.respond(file: String(cString: name), request: text)
            return reply.flatMap { strdup($0) }
        }
    }

    /// A SAORI/1.0 response to a request (nil `request`: whether the plugin is here, any answer meaning yes)
    static func respond(file: String, request: String?) -> String? {
        guard let plugin = lock.withLock({ plugins[file.lowercased()] }) else { return nil }
        guard let request else { return "SAORI/1.0 200 OK\r\n\r\n" }
        if request.hasPrefix("GET Version") { return "SAORI/1.0 200 OK\r\nCharset: UTF-8\r\n\r\n" }
        guard let (result, values) = plugin(arguments(in: request)) else {
            return "SAORI/1.0 204 No Content\r\nCharset: UTF-8\r\n\r\n"
        }
        var reply = "SAORI/1.0 200 OK\r\nCharset: UTF-8\r\nResult: \(result)\r\n"
        for (i, value) in values.enumerated() { reply += "Value\(i): \(value)\r\n" }
        return reply + "\r\n"
    }

    /// A request's Argument0, Argument1, … in order
    static func arguments(in request: String) -> [String] {
        var found = [Int: String]()
        for line in request.components(separatedBy: "\r\n") {
            guard line.hasPrefix("Argument"), let colon = line.firstIndex(of: ":"),
                  let n = Int(line[line.index(line.startIndex, offsetBy: 8)..<colon]) else { continue }
            found[n] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return (0..<(found.keys.max().map { $0 + 1 } ?? 0)).map { found[$0] ?? "" }
    }

    /// saori_cpuid: what ghosts ask it about the computer, answered for the device. A clock speed iOS doesn't give
    /// has no answer.
    static let cpuid: Plugin = { arguments in
        let version = ProcessInfo.processInfo.operatingSystemVersion
        switch arguments.first?.lowercased() ?? "" {
        case "os.name":
            #if os(iOS)
            return ("iOS", [])
            #else
            return ("macOS", [])
            #endif
        case "os.version":
            return ("\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : ""), [])
        case "os.build": return (ProcessInfo.processInfo.operatingSystemVersionString, [])
        case "cpu.name": return ("Apple \(machine)", [])
        case "cpu.vendor": return ("Apple", [])
        case "cpu.num", "cpu.cores", "cpu.threads": return (String(ProcessInfo.processInfo.activeProcessorCount), [])
        case "mem.os", "mem.phys": return (String(ProcessInfo.processInfo.physicalMemory / 1024), [])
        default: return nil
        }
    }

    /// The device's model ("iPhone16,1"; "arm64" on a Mac or the simulator)
    static var machine: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
