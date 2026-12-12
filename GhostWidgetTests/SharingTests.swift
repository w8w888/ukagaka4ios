import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// Layouts as widget_layout.json (Export / Import Layout, and in ghost packages), and shells finding their ghost
@MainActor
struct SharingTests {
    @Test func exportedLayoutReadsBackTheSame() throws {
        var settings = LayoutSettings()
        settings.charAScale = 0.85; settings.bubbleAx = 150; settings.menuPosition = "A"; settings.showTailB = false
        let data = try #require(GhostLayout.json(settings.dictionary))
        let layout = try #require(GhostLayout.parse(data))
        var copy = LayoutSettings()
        copy.apply(layout)
        #expect(Set(layout.keys) == Set(GhostLayout.keys))
        #expect(copy.charAScale == 0.85 && copy.bubbleAx == 150 && copy.menuPosition == "A" && copy.showTailB == false)
    }

    @Test func exportLeavesOutWhatIsntLayout() throws {
        let data = try #require(GhostLayout.json(["charAx": 3.0, "somethingElse": "x"]))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Array(object.keys) == ["charAx"])
    }

    @Test func importTakesOnlyKnownSettingsOfTheRightType() throws {
        let json = """
        {"charAx": 12, "showTailA": true, "activeBalloonA": "wiz",
         "charAy": true, "showTailB": 1, "fontSizeA": "big", "notASetting": 5}
        """
        let layout = try #require(GhostLayout.parse(Data(json.utf8)))
        #expect(layout["charAx"] as? Double == 12)
        #expect(layout["showTailA"] as? Bool == true)
        #expect(layout["activeBalloonA"] as? String == "wiz")
        // A true/false where a number goes, a number where true/false goes, text where a number goes, unknown keys
        #expect(layout["charAy"] == nil && layout["showTailB"] == nil && layout["fontSizeA"] == nil && layout["notASetting"] == nil)
    }

    @Test func somethingThatIsntALayoutIsRejected() {
        #expect(GhostLayout.parse(Data("[1, 2]".utf8)) == nil)
        #expect(GhostLayout.parse(Data(#"{"name": "a ghost"}"#.utf8)) == nil)
        #expect(GhostLayout.parse(Data("not json".utf8)) == nil)
    }

    let names = ["Mr. Beaver": ["Mr. Beaver"], "Nini-tan": ["さくら"], "Mayura": ["まゆら"], "Classic Sakura": ["\"さくら\""]]
    let order = ["Mr. Beaver", "Nini-tan", "Mayura", "Classic Sakura"]

    @Test func shellGoesToTheGhostWhoseCharacterItNames() {
        #expect(GhostImporter.ghost(accepting: "まゆら", characterNames: names, order: order, preferring: "Mr. Beaver") == "Mayura")
        #expect(GhostImporter.ghost(accepting: "Mayura", characterNames: names, order: order, preferring: "Mr. Beaver") == "Mayura")
        #expect(GhostImporter.ghost(accepting: "毒子", characterNames: names, order: order, preferring: "Mr. Beaver") == nil)
    }

    @Test func selectedGhostWinsWhenSeveralShareTheName() {
        // Two ghosts have a character called さくら: the selected one gets the shell
        #expect(GhostImporter.ghost(accepting: "さくら", characterNames: names, order: order, preferring: "Classic Sakura") == "Classic Sakura")
        #expect(GhostImporter.ghost(accepting: "さくら", characterNames: names, order: order, preferring: "Mr. Beaver") == "Nini-tan")
    }

    @Test func readsAcceptFromAShellPack() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("shell-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let shell = root.appendingPathComponent("usakura")
        try FileManager.default.createDirectory(at: shell, withIntermediateDirectories: true)
        try Data("charset,UTF-8\ntype,shell\nname,うささくら\naccept,さくら\ndirectory,usakura\n".utf8).write(to: shell.appendingPathComponent("install.txt"))
        #expect(GhostImporter().acceptedGhost(in: root) == "さくら")
        #expect(GhostImporter().acceptedGhost(in: shell) == "さくら")
        try FileManager.default.removeItem(at: shell.appendingPathComponent("install.txt"))
        #expect(GhostImporter().acceptedGhost(in: root) == nil)
    }
}
