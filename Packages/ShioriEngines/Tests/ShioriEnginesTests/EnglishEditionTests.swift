import Testing
import Foundation
@testable import ShioriEngines

/// An English edition being made (scripts/english): run with ENGLISH_EDITION=<original ghost/master>:<english folder>
/// and ENGLISH_EDITION_OUT=<file>. The edition is laid over a copy of the original, converted as the app converts it,
/// and has to greet, talk and answer as it would on the stage; what it says is written to the file to read through.
/// Skipped without those set.
@Suite(.serialized)
struct EnglishEditionTests {
    @Test func theEnglishEditionRuns() throws {
        let env = ProcessInfo.processInfo.environment
        guard let spec = env["ENGLISH_EDITION"], let out = env["ENGLISH_EDITION_OUT"] else { return }
        let parts = spec.split(separator: ":").map(String.init)
        let fm = FileManager.default
        let master = fm.temporaryDirectory.appendingPathComponent("english-edition-\(UUID().uuidString)/master")
        try fm.createDirectory(at: master.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: parts[0]), to: master)
        let english = URL(fileURLWithPath: parts[1])
        for name in try fm.contentsOfDirectory(atPath: english.path) where !name.hasPrefix(".") && name != "english.txt" {
            let target = master.appendingPathComponent(name)
            try? fm.removeItem(at: target)
            try fm.copyItem(at: english.appendingPathComponent(name), to: target)
        }
        if Kawari7.needsConversion(master) { try Kawari7.convert(master) }
        var environment = ShioriHost.Environment()
        environment.userName = "Alex"
        environment.english = true
        let host = try ShioriHost(directory: master, environment: environment)
        defer { host.close() }
        var said = [String]()
        func record(_ label: String, _ script: String?) { said.append("[\(label)] \(script ?? "(nothing)")") }
        record("boot", host.boot())
        for i in 0..<(Int(env["ENGLISH_EDITION_TALKS"] ?? "") ?? 120) { record("talk \(i)", host.randomTalk()) }
        for part in ["Head", "Face", "Bust", ""] { record("tap \(part)", host.tap(character: 0, part: part)) }
        record("tap kero", host.tap(character: 1, part: ""))
        for event in ["OnGhostChanging", "OnGhostChanged", "OnShellChanging", "OnVanishSelected", "OnSurfaceRestore",
                      "OnHourTimeSignal", "OnClose"] {
            record(event, host.script(for: event, ["Mayura", "manual", "Mayura", ""]))
        }
        try said.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        #expect(said.count > 10)
    }
}
