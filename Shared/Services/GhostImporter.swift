import Foundation
import SwiftUI
import Combine
import UniformTypeIdentifiers
#if canImport(ZIPFoundation)
import ZIPFoundation
import ShioriEngines

extension FileManager {
    /// Unpacks a ghost, shell or balloon package: with ZIPFoundation, else with NarArchive, which also reads what
    /// ZIPFoundation can't (LZMA-compressed entries, as Taromati2's .nar has; zip64; Shift_JIS names)
    func unzipPackage(at url: URL, to destination: URL) throws {
        do {
            try unzipItem(at: url, to: destination)
        } catch {
            // What ZIPFoundation got out before it stopped is thrown away, and the whole archive read again
            try? removeItem(at: destination)
            do { try NarArchive.extract(url, to: destination) } catch { throw error }
        }
    }
}
#endif

struct ImportResponse {
    let name: String
    let isGhost: Bool
    /// Every shell installed by this import (a shell pack can contain several).
    var shellNames: [String] = []
    /// The ghost it was installed as or into: the ghost itself, or the ghost a shell went to
    var ghost: String = ""
}

class GhostImporter: ObservableObject {
    @Published var isImporting = false
    @Published var importStatus = ""
    @Published var progress: Double = 0.0
    @Published var errorMessage: String?
    /// True while the app installs its bundled default ghosts on launch (set by BundledGhosts).
    @Published var isInstallingDefaults = false
    
    /// - Parameters:
    ///   - targetGhost: ghost that shells get installed into, unless the shell names another installed ghost
    ///     (install.txt "accept").
    ///   - overrideName: if set, a ghost is installed under this name instead of the name in install.txt.
    ///   - skipIfExists: if true, re-importing an existing ghost is a silent no-op instead of an error.
    ///   - replaceExisting: if true, an installed ghost of the same name is replaced (the Debug test ghosts).
    ///   - followAccept: false always puts shells into `targetGhost` (the app's own bundled shell packs).
    /// `@concurrent` keeps the unzip/image work off the main thread even when called from a view
    /// (with Approachable Concurrency on, a plain `async` func would run on the caller's actor).
    @concurrent
    func importFile(url: URL, targetGhost: String, overrideName: String? = nil, skipIfExists: Bool = false, replaceExisting: Bool = false,
                    followAccept: Bool = true) async -> ImportResponse? {
        let ext = url.pathExtension.lowercased()
        let isZip = ext == "zip" || ext == "nar"
        
        DispatchQueue.main.async { self.isImporting = true; self.progress = 0; self.importStatus = "Analyzing folder..."; self.errorMessage = nil }
        
        #if !canImport(ZIPFoundation)
        if isZip { DispatchQueue.main.async { self.errorMessage = "Extract archive in Files app first."; self.isImporting = false }; return nil }
        #endif
        
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        
        do {
            let coordinator = NSFileCoordinator()
            var readError: NSError?
            var finalResponse: ImportResponse?
            var localError: Error?
            
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &readError) { readURL in
                do {
                    var targetURL = readURL
                    
                    #if canImport(ZIPFoundation)
                    var tempExtractDir: URL?
                    if isZip {
                        DispatchQueue.main.async { self.importStatus = "Unzipping archive..." }
                        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
                        // ZIPFoundation's own errors are bare numbers ("error 13"): say what's wrong with the file first
                        if let problem = Self.archiveProblem(at: readURL) {
                            try? FileManager.default.removeItem(at: temp)
                            throw NSError(domain: "GhostImporter", code: 3, userInfo: [NSLocalizedDescriptionKey: problem])
                        }
                        try FileManager.default.unzipPackage(at: readURL, to: temp)
                        Self.fixWindowsPaths(in: temp)
                        targetURL = temp; tempExtractDir = temp
                    }
                    #endif
                    
                    let root = findPackageRoot(targetURL)
                    let (inferredName, isGhost) = try inferGhostNameAndType(from: root)
                    var installedShells = [String]()
                    var name = inferredName
                    var shellGhost = targetGhost
                    
                    if isGhost {
                        name = overrideName ?? inferredName
                        if ghostExists(name: name), replaceExisting {
                            try fileManager.removeItem(at: try ghostDir(name: name))
                        }
                        if ghostExists(name: name) {
                            if skipIfExists {
                                finalResponse = ImportResponse(name: name, isGhost: true, shellNames: [], ghost: name)
                                #if canImport(ZIPFoundation)
                                if let t = tempExtractDir { try? FileManager.default.removeItem(at: t) }
                                #endif
                                return
                            }
                            throw NSError(domain: "GhostImporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Ghost '\(name)' is already installed!"])
                        }
                        DispatchQueue.main.async { self.importStatus = "Processing \(name)..."; self.progress = 0.3 }
                        
                        do {
                            // Each folder under shell/ becomes its own shell; fall back to the old "merge everything" behaviour if none are found.
                            // Images are written to disk one at a time so big shells don't have to fit in memory.
                            let shellDirs = findShellDirs(in: root.appendingPathComponent("shell"))
                            if shellDirs.isEmpty {
                                _ = try processImages(in: root, to: try prepareShellDir(ghostName: name, shellName: "master"))
                                installedShells = ["master"]
                            } else {
                                for dir in shellDirs {
                                    let shellName = dir.lastPathComponent
                                    let out = try prepareShellDir(ghostName: name, shellName: shellName)
                                    if try processImages(in: dir, ignoreShellDirConstraint: true, to: out) == 0 {
                                        try? fileManager.removeItem(at: out)
                                    } else {
                                        installedShells.append(shellName)
                                    }
                                }
                                // The widget falls back to "master", so make sure one exists
                                if !installedShells.contains("master"), let first = installedShells.first {
                                    let shellsDir = try ghostDir(name: name).appendingPathComponent("shells")
                                    try fileManager.copyItem(at: shellsDir.appendingPathComponent(first), to: shellsDir.appendingPathComponent("master"))
                                    installedShells.append("master")
                                }
                            }

                            DispatchQueue.main.async { self.importStatus = "Extracting dialogues..."; self.progress = 0.8 }
                            // Written last: dialogues.json is what marks the ghost as installed (see GhostFactory)
                            let talk = try processDialogues(in: root)
                            try saveDictionary(ghostName: name, dictionary: talk.dictionary)
                            try JSONEncoder().encode(talk.events).write(to: try ghostDir(name: name).appendingPathComponent("events.json"))
                            try JSONEncoder().encode(talk.touch).write(to: try ghostDir(name: name).appendingPathComponent("touch.json"))
                            try JSONEncoder().encode(talk.choices).write(to: try ghostDir(name: name).appendingPathComponent("choices.json"))
                            // The ghost's own engine files, so the widget can run it on its engine (GhostEngineSession)
                            try GhostEngineSession.install(from: root, ghost: name)
                            try installEnglishEdition(from: root, ghost: name)
                            try saveDialogues(ghostName: name, dialogues: talk.dialogues)
                            installedShells.sort()
                            // Listed before anything is stored under the ghost's name, so the name is taken as it is
                            // (a ghost called "Sakura" isn't read as the old name of Nini-tan; see GhostFactory.normalize)
                            updateInstalledGhosts(name: name, isGhost: true)
                            // The package's own widget layout, if it has one: the ghost's look until the user changes it
                            let groupDefaults = GhostFactory.sharedDefaults
                            let layoutURL = root.appendingPathComponent("ghost/master").appendingPathComponent(GhostLayout.widgetLayoutFile)
                            if let data = try? Data(contentsOf: layoutURL), let layout = GhostLayout.parse(data) {
                                groupDefaults?.set(layout, forKey: GhostLayout.defaultStorageKey(name))
                            } else {
                                groupDefaults?.removeObject(forKey: GhostLayout.defaultStorageKey(name))
                            }
                            // The ghost's own balloon, if it comes with one; a broken balloon doesn't fail the ghost
                            // Remembered so the ghost starts with its own balloon (see GhostLayout)
                            if let balloon = installBundledBalloons(in: root).first {
                                GhostFactory.sharedDefaults?.set(balloon, forKey: GhostLayout.bundledBalloonKey(name))
                            }
                        } catch {
                            // Don't leave a half-installed ghost behind, or the next import would say it already exists
                            if let dir = try? ghostDir(name: name) { try? fileManager.removeItem(at: dir) }
                            throw error
                        }
                    } else {
                        // Shell or shell pack: every folder that directly contains surface images is one shell.
                        // It goes to the ghost it says it's for, if that ghost is installed, else to the selected one
                        let accepted = followAccept ? acceptedGhost(in: root) : nil
                        shellGhost = accepted.flatMap { installedGhost(accepting: $0, preferring: targetGhost) } ?? targetGhost
                        let shellDirs = findShellDirs(in: root)
                        if shellDirs.count <= 1 {
                            DispatchQueue.main.async { self.importStatus = "Installing Shell \(name) to \(shellGhost)..."; self.progress = 0.3 }
                            _ = try processImages(in: shellDirs.first ?? root, ignoreShellDirConstraint: true, to: try prepareShellDir(ghostName: shellGhost, shellName: name))
                            installedShells = [name]
                        } else {
                            for (i, dir) in shellDirs.enumerated() {
                                let shellName = dir.lastPathComponent
                                DispatchQueue.main.async { self.importStatus = "Installing Shell \(shellName) to \(shellGhost)..."; self.progress = 0.1 + 0.8 * Double(i) / Double(shellDirs.count) }
                                let out = try prepareShellDir(ghostName: shellGhost, shellName: shellName)
                                if try processImages(in: dir, ignoreShellDirConstraint: true, to: out) == 0 {
                                    try? fileManager.removeItem(at: out)
                                    continue
                                }
                                installedShells.append(shellName)
                            }
                            name = installedShells.first ?? name
                        }
                    }
                    
                    finalResponse = ImportResponse(name: name, isGhost: isGhost, shellNames: installedShells, ghost: isGhost ? name : shellGhost)
                    let done = isGhost ? "Success! Imported." : "Success! Added to \(shellGhost)."
                    DispatchQueue.main.async { self.updateInstalledGhosts(name: name, isGhost: isGhost); self.progress = 1.0; self.importStatus = done }
                    
                    #if canImport(ZIPFoundation)
                    if let t = tempExtractDir { try? FileManager.default.removeItem(at: t) }
                    #endif
                } catch { localError = error }
            }
            
            if let error = readError { throw error }
            if let error = localError { throw error }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.isImporting = false }
            return finalResponse
        } catch {
            DispatchQueue.main.async { self.errorMessage = "Import failed: \(error.localizedDescription)"; self.isImporting = false }
            return nil
        }
    }
    
    /// Archives made on Windows may write their paths with backslashes (`shell\master\surface0.png`), which
    /// ZIPFoundation unpacks as files with those names in the top folder. Moves each to the folder its name means.
    static func fixWindowsPaths(in folder: URL) {
        let fm = FileManager.default
        let items = (fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey])?.compactMap { $0 as? URL } ?? [])
            .filter { $0.lastPathComponent.contains("\\") }
        var emptied = [URL]()
        for item in items {
            let parts = item.lastPathComponent.split(separator: "\\").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard !parts.isEmpty else { continue }
            let target = parts.reduce(item.deletingLastPathComponent()) { $0.appendingPathComponent($1) }
            if isDirectory {
                // A folder entry ("shell\master\"): its files come as entries of their own
                try? fm.createDirectory(at: target, withIntermediateDirectories: true)
                emptied.append(item)
            } else {
                try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
                try? fm.moveItem(at: item, to: target)
            }
        }
        for dir in emptied where ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).isEmpty { try? fm.removeItem(at: dir) }
    }

    /// Why a .nar/.zip file can't be unzipped, in words, or nil if it looks like a whole zip archive: it starts with
    /// a zip header and ends with the record listing its contents (missing when the file was cut short, e.g. an
    /// iCloud Drive file that hadn't finished downloading). Some old ghosts are other archive types renamed .nar.
    static func archiveProblem(at url: URL) -> String? {
        let name = url.lastPathComponent
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "\(name) couldn't be opened." }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        guard size > 0 else {
            return "\(name) is empty. If it's in iCloud Drive, open it in the Files app first so it downloads, then try again."
        }
        try? handle.seek(toOffset: 0)
        let head = [UInt8]((try? handle.read(upToCount: 8)) ?? Data())
        func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
            head.count >= offset + bytes.count && Array(head[offset..<offset + bytes.count]) == bytes
        }
        let otherFormat: String? =
            starts([0x52, 0x61, 0x72, 0x21]) ? "a RAR archive" :
            starts([0x2D, 0x6C, 0x68], at: 2) ? "an LZH archive" :
            starts([0x37, 0x7A, 0xBC, 0xAF]) ? "a 7-Zip archive" :
            starts([0x1F, 0x8B]) ? "a gzip archive" :
            starts([0x3C]) ? "a web page, not an archive (the download may have failed)" : nil
        if let otherFormat {
            return "\(name) is \(otherFormat). Only zip archives can be imported: extract it on a computer and zip it again."
        }
        guard starts([0x50, 0x4B]) else { return "\(name) isn't a zip archive." }
        // The end record ("PK\u{5}\u{6}") is in the last 22 bytes, or further back by up to a 64 KB comment
        let tail = min(size, 22 + 65_535)
        try? handle.seek(toOffset: size - tail)
        let end = (try? handle.read(upToCount: Int(tail))) ?? Data()
        if end.range(of: Data([0x50, 0x4B, 0x05, 0x06])) == nil {
            return "\(name) is incomplete (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)), its end is missing). "
                + "If it's in iCloud Drive, wait for it to finish downloading; otherwise download it again."
        }
        return nil
    }

    let fileManager = FileManager.default
    /// Variables the ghost being read sets somewhere (and, for Kawari, its entries), which its conditions may test;
    /// filled in by processDialogues (see GhostImporter+Variables)
    var knownVariables = Set<String>()
    /// Satori's replace.txt: text replaced in a talk before its words are filled in (import time)
    var satoriReplace: [(before: String, after: String)] = []
    
    func ghostExists(name: String) -> Bool {
        if let g = GhostFactory.containerURL {
            return fileManager.fileExists(atPath: g.appendingPathComponent("Ghosts/\(name)").path)
        }
        return false
    }
    
    /// Archives usually wrap everything in a single top-level folder. Descend into it until we reach
    /// a folder that has an install.txt, a ghost/ or shell/ folder, or more than one entry. If that folder has
    /// none of them (a repository zip, e.g. Elsen's `Elsen-main/Updates/Elsen/`), the shallowest folder a few
    /// levels down that has an install.txt beside a ghost/ or shell/ folder is used instead.
    func findPackageRoot(_ dir: URL) -> URL {
        func entries(_ d: URL) -> [String] {
            ((try? fileManager.contentsOfDirectory(atPath: d.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
        }
        func isDirectory(_ u: URL) -> Bool {
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: u.path, isDirectory: &isDir) && isDir.boolValue
        }
        func hasMarker(_ names: [String]) -> Bool {
            let lower = names.map { $0.lowercased() }
            return lower.contains("install.txt") || lower.contains("ghost") || lower.contains("shell")
        }
        var current = dir
        for _ in 0..<4 {
            let names = entries(current)
            if hasMarker(names) { return current }
            guard names.count == 1 else { break }
            let next = current.appendingPathComponent(names[0])
            guard isDirectory(next) else { return current }
            current = next
        }
        guard !hasMarker(entries(current)) else { return current }
        var level = [current]
        for _ in 0..<4 {
            var below: [URL] = []
            for folder in level {
                for name in entries(folder).sorted() {
                    let child = folder.appendingPathComponent(name)
                    guard isDirectory(child) else { continue }
                    let inside = entries(child).map { $0.lowercased() }
                    if inside.contains("install.txt") && (inside.contains("ghost") || inside.contains("shell")) { return child }
                    below.append(child)
                }
            }
            level = below
        }
        return current
    }
    
    /// Installs the balloons a ghost package bundles (e.g. BTH4th's pardon/, Mayura's wiz/): top-level folders
    /// with balloon images, named as install.txt's balloon.directory spells them, else by folder name.
    @discardableResult
    func installBundledBalloons(in root: URL) -> [String] {
        let items = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var declared: String? = nil
        if let install = items.first(where: { $0.lastPathComponent.lowercased() == "install.txt" }), let data = try? Data(contentsOf: install) {
            for line in decodeFile(data: data).components(separatedBy: .newlines) where line.lowercased().hasPrefix("balloon.directory,") {
                declared = line.dropFirst("balloon.directory,".count).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let balloonImages: Set<String> = ["balloons0.png", "balloons0.jpg", "balloonk0.png", "balloonk0.jpg"]
        var installed = [String]()
        for dir in items where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let files = ((try? fileManager.contentsOfDirectory(atPath: dir.path)) ?? []).map { $0.lowercased() }
            guard files.contains(where: { balloonImages.contains($0) }) else { continue }
            let folder = dir.lastPathComponent
            let name = declared.flatMap { $0.lowercased() == folder.lowercased() ? $0 : nil } ?? folder
            if (try? BalloonImporter.install(from: dir, name: name)) != nil { installed.append(name) }
        }
        return installed
    }
    
    /// Returns every folder (at any depth under `dir`, including `dir` itself) that directly contains surface*.png files.
    func findShellDirs(in dir: URL) -> [URL] {
        var result = [URL]()
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return result }
        func containsSurfaces(_ d: URL) -> Bool {
            let items = (try? fileManager.contentsOfDirectory(atPath: d.path)) ?? []
            return items.contains { $0.lowercased().hasPrefix("surface") && $0.lowercased().hasSuffix(".png") }
        }
        if containsSurfaces(dir) { result.append(dir) }
        if let e = fileManager.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) {
            while let u = e.nextObject() as? URL {
                if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, containsSurfaces(u) {
                    result.append(u)
                }
            }
        }
        return result.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    
    /// The ghost a shell says it's for: install.txt's "accept", which names the ghost's main character (its
    /// descript.txt sakura.name). A shell pack has an install.txt per shell; they name the same ghost.
    func acceptedGhost(in root: URL) -> String? {
        let installs = [root.appendingPathComponent("install.txt")]
            + ((fileManager.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? [])
                .filter { $0.lastPathComponent.lowercased() == "install.txt" }
        for url in installs {
            guard let data = try? Data(contentsOf: url) else { continue }
            for line in decodeFile(data: data).components(separatedBy: .newlines) where line.lowercased().hasPrefix("accept,") {
                let name = line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { return name }
            }
        }
        return nil
    }

    /// The installed ghost a shell's "accept" name means: one installed under that name, or whose main character has
    /// it (kept as the ghost's "sakuraname" word at import)
    func installedGhost(accepting accept: String, preferring preferred: String) -> String? {
        let groupURL = GhostFactory.containerURL
        let names = Dictionary(uniqueKeysWithValues: GhostFactory.installedGhostNames().map {
            ($0, GhostDictionary.load(ghostName: $0, groupURL: groupURL, original: true).entries["sakuraname"] ?? [])
        })
        return Self.ghost(accepting: accept, characterNames: names, order: GhostFactory.installedGhostNames(), preferring: preferred)
    }

    /// `characterNames`: each ghost's main character names. The preferred ghost (the one selected) wins if it
    /// matches, since many ghosts share a character name (Sakura); then a ghost of that name, then the rest in `order`.
    static func ghost(accepting accept: String, characterNames: [String: [String]], order: [String], preferring preferred: String) -> String? {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
        func matches(_ ghost: String) -> Bool { ghost == accept || (characterNames[ghost] ?? []).map(clean).contains(accept) }
        if matches(preferred) { return preferred }
        return order.first { $0 == accept } ?? order.first(where: matches)
    }

    func inferGhostNameAndType(from dir: URL) throws -> (String, Bool) {
        var outName = dir.lastPathComponent
        var declaredType: String? = nil
        let installURL = ((try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .first { $0.lastPathComponent.lowercased() == "install.txt" }
        if let fileURL = installURL, let data = try? Data(contentsOf: fileURL) {
            let content = decodeFile(data: data)
            for line in content.components(separatedBy: .newlines) {
                let l = line.lowercased()
                if l.hasPrefix("type,") {
                    declaredType = l.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if l.hasPrefix("name,") {
                    let nm = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !nm.isEmpty { outName = GhostFactory.folderSafeName(nm) }
                }
            }
        }
        let isGhost: Bool
        if let t = declaredType {
            isGhost = (t == "ghost")
        } else {
            // No install.txt: it's a ghost only if it has a ghost/ folder
            isGhost = fileManager.fileExists(atPath: dir.appendingPathComponent("ghost").path)
        }
        return (outName, isGhost)
    }
    
    func ghostDir(name: String) throws -> URL {
        guard let groupURL = GhostFactory.containerURL else { throw NSError(domain: "GhostImporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "No App Group Accessible"]) }
        return groupURL.appendingPathComponent("Ghosts").appendingPathComponent(name)
    }

    /// Creates an empty Ghosts/<ghost>/shells/<shell> folder, replacing any existing one.
    func prepareShellDir(ghostName: String, shellName: String) throws -> URL {
        let shellDir = try ghostDir(name: ghostName).appendingPathComponent("shells").appendingPathComponent(shellName)
        if fileManager.fileExists(atPath: shellDir.path) { try fileManager.removeItem(at: shellDir) }
        try fileManager.createDirectory(at: shellDir, withIntermediateDirectories: true)
        return shellDir
    }

    /// The package's English edition, if it has one (english/ beside ghost/: translated copies of ghost/master files at
    /// the same paths, and english.txt): its converted lines as the ghost's English (*.en.json, read when English is
    /// applied) and its engine files (GhostEngineSession.installEnglish). Called after the original is installed.
    func installEnglishEdition(from root: URL, ghost: String) throws {
        func child(_ dir: URL, _ name: String) -> URL? {
            ((try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).first { $0.lastPathComponent.lowercased() == name }
        }
        guard let english = child(root, "english"), let master = child(root, "ghost").flatMap({ child($0, "master") }),
              let manifest = child(english, GhostEngineSession.editionFile) else { return }
        // The package as the English edition: its ghost/master with the translated files laid over it
        let temp = fileManager.temporaryDirectory.appendingPathComponent("English-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: temp) }
        let englishMaster = temp.appendingPathComponent("ghost/master")
        try fileManager.createDirectory(at: englishMaster.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.copyItem(at: master, to: englishMaster)
        let base = english.standardizedFileURL.path + "/"
        for case let file as URL in fileManager.enumerator(at: english, includingPropertiesForKeys: [.isDirectoryKey]) ?? FileManager.DirectoryEnumerator() {
            guard (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true, file.lastPathComponent != manifest.lastPathComponent else { continue }
            let relative = String(file.standardizedFileURL.path.dropFirst(base.count))
            // The original's own name for the file (iOS names are case-sensitive; Windows packages often aren't)
            let existing = fileManager.subpaths(atPath: englishMaster.path)?.first { $0.lowercased() == relative.lowercased() } ?? relative
            let target = englishMaster.appendingPathComponent(existing)
            try? fileManager.removeItem(at: target)
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: file, to: target)
        }
        let talk = try processDialogues(in: temp)
        let dir = try ghostDir(name: ghost)
        try JSONEncoder().encode(talk.dictionary).write(to: dir.appendingPathComponent("dictionary.en.json"))
        try JSONEncoder().encode(talk.events).write(to: dir.appendingPathComponent("events.en.json"))
        try JSONEncoder().encode(talk.touch).write(to: dir.appendingPathComponent("touch.en.json"))
        try JSONEncoder().encode(talk.choices).write(to: dir.appendingPathComponent("choices.en.json"))
        try JSONEncoder().encode(talk.dialogues).write(to: dir.appendingPathComponent("dialogues.en.json"))
        let info = String(data: (try? Data(contentsOf: manifest)) ?? Data(), encoding: .utf8) ?? ""
        try GhostEngineSession.installEnglish(from: englishMaster, ghost: ghost, shared: GhostEngineSession.editionInfo(info).shared)
        // Last: it marks the ghost as having an English edition
        let marker = dir.appendingPathComponent(GhostEngineSession.editionFile)
        try? fileManager.removeItem(at: marker)
        try fileManager.copyItem(at: manifest, to: marker)
    }

    func saveDictionary(ghostName: String, dictionary: [String: [String]]) throws {
        let dir = try ghostDir(name: ghostName)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(dictionary).write(to: dir.appendingPathComponent("dictionary.json"))
    }
    
    func saveDialogues(ghostName: String, dialogues: [GhostConversation]) throws {
        let dir = try ghostDir(name: ghostName)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(dialogues)
        try data.write(to: dir.appendingPathComponent("dialogues.json"))
    }
    
    func updateInstalledGhosts(name: String, isGhost: Bool) {
        if isGhost {
            let defaults = GhostFactory.sharedDefaults
            var ghosts = defaults?.stringArray(forKey: "installedGhosts") ?? []
            if !ghosts.contains(name) { ghosts.append(name); defaults?.set(ghosts, forKey: "installedGhosts") }
        }
    }
}

