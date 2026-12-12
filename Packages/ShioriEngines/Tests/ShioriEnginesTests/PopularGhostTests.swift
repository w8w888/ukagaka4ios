import Testing
import Foundation
@testable import ShioriEngines

/// Well-known ghosts from outside the project (reference_files/, for testing only: see todo.md "Test ghosts"), run
/// as the stage runs them. They cover what the hand-picked samples don't: SSP's own ghosts, AYA5-era dictionaries,
/// a YAYA renamed and kept in a subfolder, LZMA-packed and Windows-pathed archives.
@Suite(.serialized)
struct PopularGhostTests {
    static let ghosts: [String] = [
        "emily4",                    // Emily/Phase4.5, SSP's default ghost (YAYA)
        "syoko", "mobilemaster",     // SSP's other ghosts (YAYA; mobilemaster's paths are Windows ones)
        "K3R",                       // このみ3rd/Reloaded (aya5.dll, run on YAYA)
        "ponyaduma",                 // ぽにゃづま (YAYA, UTF-8)
        "Taromati2",                 // YAYA as shiori/aya.dll, the package LZMA-compressed and in a folder of its own
        "elsen",                     // Elsen (aya5.dll, English)
        "ssp_angel", "needle", "the_garden_of_lost_souls",  // Zichqec's (YAYA, English)
    ]

    func open(_ nar: String) throws -> ShioriHost {
        var environment = ShioriHost.Environment()
        environment.userName = "Alex"
        return try ShioriHost(directory: try SampleGhosts.master(nar), environment: environment)
    }

    @Test(arguments: ghosts)
    func greetsAndTalks(_ nar: String) throws {
        let host = try open(nar)
        defer { host.close() }
        #expect(host.kind == .yaya)
        let started = ContinuousClock.now
        // Taromati2 needs ghost/master/profile/ and Windows' SPLITPATH (PATCHES.md 11), else it calls itself without end
        let boot = try #require(host.boot(), "\(nar) said nothing on boot")
        // Taromati2 keeps its greeting for a quiet OnSecondChange after boot (the second)
        var greeting = boot
        for second in 1...5 where !ScriptCommands.showsText(greeting) {
            greeting = host.secondChange(canTalk: true, idleSeconds: second) ?? ""
        }
        #expect(ScriptCommands.showsText(greeting), "\(nar) said nothing on boot: \(boot.prefix(200))")
        var talked = 0
        for _ in 0..<3 where host.randomTalk().map(ScriptCommands.showsText) == true { talked += 1 }
        // syoko and K3R raise 'OnAiTalk' for a function named OnAITalk (PATCHES.md 10)
        #expect(talked > 0, "\(nar) never talked")
        // A head tap answers something (a line or a menu) without throwing the engine
        _ = host.tap(character: 0, part: "Head")
        #expect(ContinuousClock.now - started < .seconds(10))
    }

    @Test func taromati2LoadsFromItsSubfolder() throws {
        let master = try SampleGhosts.master("Taromati2")
        #expect(ShioriKind.detect(in: master) == .yaya)
        #expect(ShioriKind.engineFolder(in: master).lastPathComponent == "shiori")
    }

    @Test func lzmaPackagesUnpack() throws {
        let url = try SampleGhosts.package("Taromati2")
        #expect(NarArchive.methods(in: url).contains(14))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lzma-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try NarArchive.extract(url, to: dir)
        let descript = try String(contentsOf: dir.appendingPathComponent("Taromati2/ghost/master/descript.txt"), encoding: .utf8)
        #expect(descript.contains("name,Taromati2"))
    }

    @Test func windowsPathsBecomeFolders() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("winpath-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try NarArchive.extract(try SampleGhosts.package("ssp_angel"), to: dir)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("ghost/master/descript.txt").path))
    }
}
