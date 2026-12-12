import Foundation
import Combine
import ZIPFoundation

/// .nar packages opened in the app from Files, Safari, Mail or AirDrop ("Open in Ukagaka Widget"), as SSP installs a
/// package dropped on a ghost. Kept until the stage takes them (StageHome), which installs them and tells the ghosts
/// out (OnInstallComplete).
@MainActor
final class OpenedPackages: ObservableObject {
    static let shared = OpenedPackages()
    @Published var pending: [URL] = []
}

/// A package installed: what SSP tells ghosts about it (OnInstallComplete: Reference0 the type, 1 its name, 2 a balloon
/// that came with a ghost), and the ghost it is or went to
struct InstalledPackage: Equatable {
    /// "ghost", "shell", "balloon" or "ghost with balloon"
    var type: String
    var name: String
    var balloon: String?
    /// The ghost installed, or the one a shell went to ("" for a balloon)
    var ghost: String

    var references: [String] { [type, name, balloon ?? ""] }
}

enum PackageInstaller {
    /// Installs a package (a .nar or .zip): a balloon with the balloon importer, anything else (a ghost, a shell for a
    /// ghost) with the ghost importer, a shell going to `targetGhost` unless it names its own. Throws a message to show.
    static func install(_ url: URL, targetGhost: String, importer: GhostImporter) async throws -> InstalledPackage {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        if let problem = GhostImporter.archiveProblem(at: url) { throw InstallError(message: problem) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Opened-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.unzipPackage(at: url, to: folder)
        } catch {
            throw InstallError(message: "\(url.lastPathComponent) couldn't be unpacked.")
        }
        GhostImporter.fixWindowsPaths(in: folder)
        let root = importer.findPackageRoot(folder)
        let install = Self.installTxt(in: root)
        if install["type"]?.lowercased() == "balloon" {
            let name = install["name"].map(GhostFactory.folderSafeName) ?? url.deletingPathExtension().lastPathComponent
            do { try BalloonImporter.install(from: root, name: name) } catch { throw InstallError(message: error.localizedDescription) }
            return InstalledPackage(type: "balloon", name: name, ghost: "")
        }
        guard let response = await importer.importFile(url: root, targetGhost: targetGhost) else {
            throw InstallError(message: await MainActor.run { importer.errorMessage } ?? "\(url.lastPathComponent) couldn't be installed.")
        }
        if response.isGhost {
            let ghost = GhostFactory.normalize(response.name)
            let balloon = install["balloon.directory"] ?? install["balloon.source.directory"]
            return InstalledPackage(type: balloon == nil ? "ghost" : "ghost with balloon", name: response.name, balloon: balloon, ghost: ghost)
        }
        return InstalledPackage(type: "shell", name: response.shellNames.first ?? response.name,
                                ghost: GhostFactory.normalize(response.ghost.isEmpty ? targetGhost : response.ghost))
    }

    /// install.txt's (or another such file's) `key,value` lines (keys lowercased; the first of each)
    static func installTxt(in folder: URL, file name: String = "install.txt") -> [String: String] {
        let file = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .first { $0.lastPathComponent.lowercased() == name }
        guard let file, let data = try? Data(contentsOf: file) else { return [:] }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) ?? ""
        var out = [String: String]()
        for line in text.components(separatedBy: .newlines) {
            guard let comma = line.firstIndex(of: ",") else { continue }
            let key = line[..<comma].trimmingCharacters(in: .whitespaces).lowercased()
            if out[key] == nil { out[key] = line[line.index(after: comma)...].trimmingCharacters(in: .whitespaces) }
        }
        return out
    }

    struct InstallError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }
}
