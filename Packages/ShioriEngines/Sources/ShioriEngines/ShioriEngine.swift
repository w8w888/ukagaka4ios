import Foundation
import CKawari
import CSatori
import CYAYA

/// The dictionary engines (SHIORI) built into the package
public enum ShioriKind: String, Sendable, Codable, CaseIterable {
    case kawari, satori, yaya

    /// The engine a ghost's `ghost/master` folder is written for, or nil when it isn't one of ours (Misaka, old AYA,
    /// a ghost with no dictionary engine). Reads descript.txt's `shiori,` line, then looks for each engine's files.
    public static func detect(in master: URL) -> ShioriKind? {
        let files = Set(((try? FileManager.default.contentsOfDirectory(atPath: master.path)) ?? []).map { $0.lowercased() })
        // descript.txt is ASCII in its keys whatever its charset, so Latin-1 reads the line safely
        if let data = try? Data(contentsOf: master.appendingPathComponent("descript.txt")),
           let text = String(data: data, encoding: .isoLatin1),
           let line = text.components(separatedBy: .newlines).first(where: { $0.lowercased().hasPrefix("shiori,") }) {
            let dll = line.dropFirst("shiori,".count).trimmingCharacters(in: .whitespaces).lowercased()
            if dll.contains("satori") { return .satori }
            if dll.contains("yaya") { return .yaya }
            if dll.contains("kawari") { return .kawari }
            // A YAYA built under another name (Taromati2's shiori/aya.dll): the dll itself says it's YAYA. Read before
            // the AYA rules below, which would take an aya.dll for the old AYA.
            if let file = dllFile(in: master), dllIsYAYA(file) { return .yaya }
            // aya5.dll ghosts run on YAYA when they have a YAYA-style config; plain AYA (aya.dll) doesn't
            if dll.contains("aya5"), files.contains("aya5.txt") || files.contains("yaya.txt") { return .yaya }
            // A renamed YAYA (shiori.dll, ghostname.dll, …): its config is the dll's name with .txt, naming its
            // dictionaries in `dic,` / `dicdir,` lines (AYA's aya.txt has those too, but aya.dll is ruled out above)
            let config = (dll.hasSuffix(".dll") ? String(dll.dropLast(4)) : dll) + ".txt"
            if !dll.hasPrefix("aya."), !dll.hasSuffix("/aya.dll"), files.contains(config),
               YAYAConfig.namesDictionaries(master.appendingPathComponent(config)) { return .yaya }
        }
        // shiori.dll (the default name) or no line at all: the engine's own files tell
        if files.contains("satori_conf.txt") { return .satori }
        if files.contains("yaya.txt") { return .yaya }
        if files.contains("kawarirc.kis") || files.contains("kawari.ini") { return .kawari }
        return nil
    }

    /// The `shiori,` line's dll, as a path inside `master` (Windows separators turned around); nil without one
    static func dllPath(in master: URL) -> String? {
        guard let data = try? Data(contentsOf: master.appendingPathComponent("descript.txt")),
              let text = String(data: data, encoding: .isoLatin1),
              let line = text.components(separatedBy: .newlines).first(where: { $0.lowercased().hasPrefix("shiori,") }) else { return nil }
        let path = line.dropFirst("shiori,".count).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/")
        let parts = path.split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }

    /// The dll the `shiori,` line names, when it's there
    static func dllFile(in master: URL) -> URL? {
        guard let path = dllPath(in: master) else { return nil }
        let file = master.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Whether a Windows dll was built from YAYA: its bytes name it ("yaya.dll", or the "yaya-shiori" build folder)
    static func dllIsYAYA(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return false }
        return data.range(of: Data("yaya.dll".utf8)) != nil || data.range(of: Data("yaya-shiori".utf8)) != nil
    }

    /// The folder the engine is loaded from: the dll's own folder, as SSP does, when descript.txt puts it in a
    /// subfolder of ghost/master (`shiori,shiori/aya.dll`, whose config moves its base back up with `basepath, ..`)
    public static func engineFolder(in master: URL) -> URL {
        guard let path = dllPath(in: master), path.contains("/") else { return master }
        let folder = master.appendingPathComponent(path).deletingLastPathComponent()
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) && isFolder.boolValue ? folder : master
    }

    /// The charset an engine reads requests in before it has said otherwise: Kawari works in Shift_JIS, Satori
    /// answers in the request's charset, and YAYA uses its configured `charset.output` (UTF-8 unless set).
    func defaultCharset(in master: URL) -> ShioriCharset {
        switch self {
        case .kawari: return .shiftJIS
        case .satori: return .utf8
        case .yaya: return YAYAConfig.outputCharset(in: Self.engineFolder(in: master)) ?? .utf8
        }
    }
}

/// An engine's three SHIORI calls. The engines are plain C entry points (`include/C*.h`); this protocol lets the
/// host be tested with a scripted stand-in.
public protocol ShioriEngine: Sendable {
    /// Loads the ghost whose `ghost/master` folder is `directory`. Returns the instance, or nil if it failed.
    func load(_ directory: URL) -> Int?
    /// Sends one SHIORI request (already encoded) and returns the raw response
    func request(_ instance: Int, _ request: Data) -> Data?
    /// Unloads the instance; the engine writes its save files here
    func unload(_ instance: Int)
}

/// One of the built-in engines. Every call to any of them goes through one lock, because the engines keep global
/// state and aren't thread-safe (calls from two threads crash), and runs on a thread with a large stack (`EngineThread`).
public struct NativeShioriEngine: ShioriEngine {
    public let kind: ShioriKind

    public init(_ kind: ShioriKind) { self.kind = kind }

    private static let lock = NSLock()

    private static func run<T>(_ body: @escaping () -> T) -> T {
        lock.withLock { EngineThread.run(body) }
    }

    public func load(_ directory: URL) -> Int? {
        var path = directory.path
        if !path.hasSuffix("/") { path += "/" }
        let id = Self.run {
            path.withCString { dir -> Int in
                let len = strlen(dir)
                switch kind {
                case .kawari: return kawari_shiori_load(dir, len)
                case .satori: return satori_shiori_load(dir, len)
                case .yaya: return yaya_shiori_load(dir, len)
                }
            }
        }
        return id > 0 ? id : nil
    }

    public func request(_ instance: Int, _ request: Data) -> Data? {
        Self.run {
            // The bridges copy the request before the engine takes it, and hand back a malloc'd response that we free
            var len = request.count
            let response: UnsafeMutablePointer<CChar>? = request.withUnsafeBytes { raw in
                let bytes = raw.bindMemory(to: CChar.self).baseAddress!
                switch kind {
                case .kawari: return kawari_shiori_request(instance, bytes, &len)
                case .satori: return satori_shiori_request(instance, bytes, &len)
                case .yaya: return yaya_shiori_request(instance, bytes, &len)
                }
            }
            guard let response else { return nil }
            defer { free(response) }
            return Data(bytes: response, count: len)
        }
    }

    public func unload(_ instance: Int) {
        Self.run {
            switch kind {
            case .kawari: _ = kawari_shiori_unload(instance)
            case .satori: _ = satori_shiori_unload(instance)
            case .yaya: _ = yaya_shiori_unload(instance)
            }
        }
    }
}

/// Runs an engine call on a thread of its own with a large stack, waiting for it. Ghosts' scripts call themselves (a talk
/// that picks again when it was said lately, say), each level taking kilobytes of stack in the engine, and the threads
/// Swift runs actors and tasks on have only 512 KB: now and then a talk went past the end and crashed (SIGBUS).
enum EngineThread {
    /// Only what's used of it takes memory
    static let stackSize = 2 << 20

    static func run<T>(_ body: @escaping () -> T) -> T {
        // The caller waits until `body` has run, so neither it nor the result is used by two threads at once
        nonisolated(unsafe) var result: T?
        nonisolated(unsafe) let body = body
        let ghost = SaoriBuiltins.callingGhost
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            // Plugins ask which ghost is calling by thread
            autoreleasepool {
                if let ghost { result = SaoriBuiltins.calling(from: ghost, body) } else { result = body() }
            }
            done.signal()
        }
        thread.name = "Ghost engine"
        thread.stackSize = stackSize
        thread.qualityOfService = Thread.current.qualityOfService
        thread.start()
        done.wait()
        return result!
    }
}

/// The bits of YAYA's config file (`yaya.txt`) the host needs
enum YAYAConfig {
    /// The config file YAYA reads: yaya.txt, else the `.txt` beside one of the ghost's dlls, the first by name (as
    /// patched in CBasis::SetPath, PATCHES.md 5)
    static func file(in master: URL) -> URL? {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: master.path)) ?? []).sorted()
        if names.contains("yaya.txt") { return master.appendingPathComponent("yaya.txt") }
        let dlls = names.filter { $0.lowercased().hasSuffix(".dll") }
        return dlls.lazy.map { String($0.dropLast(4)) + ".txt" }.first(where: names.contains).map(master.appendingPathComponent)
    }

    /// Whether a config file lists dictionaries the YAYA way (`dic, file` or `dicdir, folder` lines)
    static func namesDictionaries(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .isoLatin1) else { return false }
        return text.components(separatedBy: .newlines).contains {
            let key = $0.split(separator: ",", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces).lowercased()
            return key == "dic" || key == "dicdir"
        }
    }

    /// The charset YAYA reads requests in: `charset.output`, or the general `charset` (the last one wins, as in YAYA)
    static func outputCharset(in master: URL) -> ShioriCharset? {
        guard let data = file(in: master).flatMap({ try? Data(contentsOf: $0) }),
              let text = String(data: data, encoding: .isoLatin1) else { return nil }
        var charset: ShioriCharset?
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard parts.count == 2, parts[0] == "charset" || parts[0] == "charset.output" else { continue }
            let value = parts[1].split(separator: "/").first.map(String.init) ?? parts[1]  // drop a trailing // comment
            if let found = ShioriCharset(name: value.trimmingCharacters(in: .whitespaces)) { charset = found }
        }
        return charset
    }
}
