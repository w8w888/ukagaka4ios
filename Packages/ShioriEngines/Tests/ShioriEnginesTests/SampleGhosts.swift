import Foundation
import Testing
@testable import ShioriEngines

/// The sample ghosts in reference_files/, unpacked fresh for each test (the engines write their save files into them)
enum SampleGhosts {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The package `nar`.nar: from reference_files/, else the app's bundled or test ghosts. Most sample ghosts can't
    /// be redistributed, so the public repository doesn't have them: a test that needs a missing one is skipped
    /// (cancelled, with the package to add to reference_files/ to run it), not failed.
    static func package(_ nar: String) throws -> URL {
        let places = ["reference_files/\(nar).nar", "Ghost_Widget_Project/DefaultNars/\(nar).nar",
                      "Ghost_Widget_Project/TestGhosts/test_\(nar).nar"]
        guard let url = places.map({ repo.appendingPathComponent($0) })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            try Test.cancel("Needs \(nar).nar in reference_files/ (a third-party ghost this repository can't include)")
        }
        return url
    }

    /// A fresh copy of `nar`'s ghost/master folder (see `package`)
    static func master(_ nar: String) throws -> URL {
        let url = try package(nar)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shiori-\(nar)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Read as the app reads a package it can't open with ZIPFoundation (LZMA entries, Windows paths)
        try NarArchive.extract(url, to: dir)
        guard let master = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?
            .compactMap({ $0 as? URL }).first(where: { $0.path.hasSuffix("ghost/master") }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return master
    }

    /// An empty folder (YAYA starts in shell mode in one)
    static func emptyFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shiori-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
