import Testing
import Foundation
#if canImport(UIKit)
import UIKit
#endif
@testable import Ukagaka_Ghost_Widget

/// Reading ghosts' dictionaries: Kawari and Satori talk, events, tap reactions and choices. Each test writes a tiny
/// ghost to a temporary folder and reads it the way an import does (nothing is installed).
@MainActor
struct ImporterTests {
    /// Reads a ghost whose ghost/master folder holds `files` (name -> contents)
    func read(_ files: [String: String]) throws -> (dialogues: [GhostConversation], dictionary: [String: [String]], events: [String: [GhostConversation]], touch: [String: [GhostConversation]], choices: [String: [GhostConversation]]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ghost-test-\(UUID().uuidString)")
        let master = root.appendingPathComponent("ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (name, text) in files { try Data(text.utf8).write(to: master.appendingPathComponent(name)) }
        return try GhostImporter().processDialogues(in: root)
    }

    /// Each turn as "character:text"; a turn's text starts with its expression ([SURF:surfaceN]) when it sets one
    func texts(_ line: GhostConversation) -> [String] { line.orderedTurns.map { "\($0.character):\($0.text)" } }

    static let kawari = """
    sentence : (
    \t\\0\\s[0]Hello.\\1\\s[10]Hi there.\\e
    )
    sentence : (
    \t\\0\\s[5]Want the tour?\\q[Yes please,TourYes]\\q[No,TourNo]\\e
    )
    TourYes : (
    \t\\0\\s[0]Here we go.\\e
    )
    TourNo : (
    \t\\0\\s[0]Fine.\\e
    )
    TalkFirstBoot : (
    \t\\0\\s[0]Nice to meet you.\\e
    )
    Character0Doubleclick.Head : (
    \t\\0\\s[5]Hey, my head!\\e
    )
    fruit : apple, pear
    """

    @Test func kawariTalkBecomesTurnsInSpeakingOrder() throws {
        let ghost = try read(["dict.txt": Self.kawari])
        #expect(ghost.dialogues.count == 2)
        let hello = try #require(ghost.dialogues.first { $0.charA_text.contains("Hello") })
        #expect(texts(hello) == ["0:[SURF:surface0]Hello.", "1:[SURF:surface10]Hi there."])
        #expect(hello.charA_surface == "surface0")
        #expect(hello.charB_surface == "surface10")
    }

    @Test func kawariChoicesAndWhatTheyLeadTo() throws {
        let ghost = try read(["dict.txt": Self.kawari])
        let question = try #require(ghost.dialogues.first { $0.choices != nil })
        #expect(question.choices == [GhostChoice(label: "Yes please", id: "TourYes"), GhostChoice(label: "No", id: "TourNo")])
        #expect(ghost.choices["TourYes"]?.first.map(texts) == ["0:[SURF:surface0]Here we go."])
        #expect(ghost.choices["TourNo"]?.first.map(texts) == ["0:[SURF:surface0]Fine."])
    }

    @Test func kawariEventsTouchAndWords() throws {
        let ghost = try read(["dict.txt": Self.kawari])
        #expect(ghost.events["firstboot"]?.first.map(texts) == ["0:[SURF:surface0]Nice to meet you."])
        #expect(ghost.touch["touch.0.head"]?.first.map(texts) == ["0:[SURF:surface5]Hey, my head!"])
        #expect(ghost.dictionary["fruit"] == ["apple", "pear"])
    }

    @Test func satoriTalkAlternatesSpeakers() throws {
        let ghost = try read([
            "satori_conf.txt": "",
            "dic_talk.txt": "＊\n：こんにちは。\n：やあ。\n"
        ])
        let line = try #require(ghost.dialogues.first)
        #expect(texts(line) == ["0:こんにちは。", "1:やあ。"])
    }

    @Test func satoriRandomNumbersAndReplacements() throws {
        let ghost = try read([
            "satori_conf.txt": "",
            "replace.txt": "Ｕ０\t（ユーザ名）さん\n",
            "replace_after.txt": "さんさん\tさん\n",
            "dic_talk.txt": "＊\n：Ｕ０、（乱数１～３）回目ですね。\n"
        ])
        let line = try #require(ghost.dialogues.first)
        #expect(texts(line) == ["0:${ユーザ名}さん、$(randrange 1 3)回目ですね。"])
        // At play time the number is drawn, and replace_after.txt tidies what was filled in
        var dictionary = GhostDictionary(entries: ghost.dictionary)
        dictionary.variables["ユーザ名"] = "田中さん"
        let played = dictionary.expand(line, userName: "")
        let said = try #require(played.orderedTurns.first?.text)
        #expect(["田中さん、1回目ですね。", "田中さん、2回目ですね。", "田中さん、3回目ですね。"].contains(said))
    }

    @Test func satoriHeaderConditionsAndDateJumps() throws {
        let ghost = try read([
            "satori_conf.txt": "",
            "dic_talk.txt": """
            ＄flag\t０
            ＊\t（flag）＝＝１
            ：Flag is set.
            ＊
            ：Today is...
            ＞（現在月）月（現在日）日
            ＊12月25日
            ：Christmas!
            ＊1月1日
            ：New year!
            """
        ])
        let flagged = try #require(ghost.dialogues.first { $0.charA_text.contains("Flag is set") })
        #expect(flagged.when == [GhostCondition(lhs: "${flag}", op: "==", rhs: "１")])
        let christmas = try #require(ghost.dialogues.first { $0.charB_text.contains("Christmas") })
        #expect(christmas.when == [GhostCondition(lhs: "%month", op: "==", rhs: "12"), GhostCondition(lhs: "%day", op: "==", rhs: "25")])
        let dictionary = GhostDictionary(entries: ghost.dictionary)
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
        #expect(dictionary.holds(christmas, date: date))
        #expect(!dictionary.holds(try #require(ghost.dialogues.first { $0.charB_text.contains("New year") }), date: date))
        // The line on its own is for the other days only
        let plain = ghost.dialogues.filter { $0.charA_text.contains("Today is") && !$0.charB_text.contains("!") }
        #expect(!plain.isEmpty)
        #expect(!plain.contains { dictionary.holds($0, date: date) })
        let other = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
        #expect(plain.contains { dictionary.holds($0, date: other) })
    }

    @Test func satoriFollowUpTalksAndVariableJumps() throws {
        let ghost = try read([
            "satori_conf.txt": "",
            "dic_talk.txt": """
            ＊
            ：Once upon a time...
            ＄次から（乱数１～２）回目のトーク\t続き
            ＊続き
            ：...and they lived happily.
            ＊
            ＄季節\t春
            ：It's...
            ＞（季節）の話
            ＊春の話
            ：Spring!
            ＊夏の話
            ：Summer!
            """
        ])
        let story = try #require(ghost.dialogues.first { $0.charA_text.contains("Once upon") })
        #expect(story.charA_text.contains("[SET:§later.続き="))
        #expect(ghost.events["later.続き"]?.first?.charA_text.contains("happily") == true)
        // Built from the ghost's own variable: one version per block it can name
        let spring = try #require(ghost.dialogues.first { $0.charA_text.contains("Spring") || $0.charB_text.contains("Spring") })
        #expect(spring.when == [GhostCondition(lhs: "${季節}", op: "==", rhs: "春")])
        #expect(ghost.dialogues.contains { ($0.charA_text + $0.charB_text).contains("Summer") })
    }

    @Test func followUpsComeWhenTheirTurnDoes() {
        var variables = ["§later.a": "2", "§later.b": "1", "x": "5"]
        #expect(GhostDictionary.dueFollowUp(&variables) == "b")
        #expect(variables == ["§later.a": "1", "x": "5"])
        #expect(GhostDictionary.dueFollowUp(&variables) == "a")
        #expect(GhostDictionary.dueFollowUp(&variables) == nil)
        #expect(variables == ["x": "5"])
    }

    @Test func kawariEncryptedDictionariesAndModes() throws {
        // !KAWA0000: Base64 of the text, each byte XOR 0xCC
        func encrypted(_ line: String) -> String { "!KAWA0000" + Data(Array(line.utf8).map { $0 ^ 0xCC }).base64EncodedString() }
        let ghost = try read(["dict.txt": [
            encrypted(#"Tea1.sentence1 : \0\s[0]Tea time.\e"#),
            encrypted(#"Tea2.sentence1 : \0\s[0]Second cup.$(setstr Mode Tea1)\e"#),
            encrypted(#"start : $(setstr Mode Tea1)$(setstr Mode Tea1)$(setstr Mode Tea2)"#),
        ].joined(separator: "\r\n")])
        let tea = try #require(ghost.dialogues.first { $0.charA_text.contains("Tea time") })
        let second = try #require(ghost.dialogues.first { $0.charA_text.contains("Second cup") })
        // The usual mode's talk plays until another mode is set; the other's only in its mode
        #expect(tea.when == [GhostCondition(lhs: "${Mode}", op: "!=", rhs: "Tea2")])
        #expect(second.when == [GhostCondition(lhs: "${Mode}", op: "==", rhs: "Tea2")])
        var dictionary = GhostDictionary(entries: ghost.dictionary)
        #expect(dictionary.holds(tea) && !dictionary.holds(second))
        dictionary.variables["Mode"] = "Tea2"
        #expect(!dictionary.holds(tea) && dictionary.holds(second))
        // !KAWA0001 carries its own key
        let keyed = "!KAWA0001" + Data([0x21] + Array("a : b".utf8).map { $0 ^ 0x21 }).base64EncodedString()
        #expect(String(decoding: GhostImporter.decryptKawari(Data(keyed.utf8)), as: UTF8.self) == "a : b")
    }

    @Test func kawariRandomNumbers() {
        let dictionary = GhostDictionary()
        #expect(dictionary.expand("$(rand 1)/$(randrange 4 4)", userName: "") == "0/4")
        #expect(dictionary.expand("$(randrange 5 9)", userName: "", random: false) == "5")
    }

    @Test func choiceTags() {
        #expect(GhostImporter.choice(from: "\\q[Show me around,TutMenu1]") == GhostChoice(label: "Show me around", id: "TutMenu1"))
        // The older form puts the id first
        #expect(GhostImporter.choice(from: "\\q0[TutMenu1][Show me around]") == GhostChoice(label: "Show me around", id: "TutMenu1"))
        #expect(GhostImporter.choice(from: "\\q[No id]") == nil)
    }

    @Test func packageNamesAreSafeFolderNames() {
        #expect(GhostFactory.folderSafeName("Mayura") == "Mayura")
        #expect(GhostFactory.folderSafeName("a/b\\c:d") == "a-b-c-d")
        #expect(!GhostFactory.folderSafeName("../evil").contains("/"))
        #expect(GhostFactory.folderSafeName("  ..  ") == "Ghost")
        #expect(GhostFactory.folderSafeName("") == "Ghost")
    }

    @Test func aGhostThatWasNeverInstalledIsntInstalled() {
        // The widget shows its "open the app" card for these
        #expect(!GhostFactory.isInstalled("No Such Ghost \(UUID().uuidString)"))
    }

    @Test func oldSakuraNameMeansNiniTan() {
        // Unless a ghost really called Sakura is installed
        if !(GhostFactory.sharedDefaults?.stringArray(forKey: "installedGhosts") ?? []).contains("Sakura") {
            #expect(GhostFactory.normalize("Sakura") == "Nini-tan")
        }
        #expect(GhostFactory.normalize("Mayura") == "Mayura")
    }
}

/// Files that can't be imported are explained before ZIPFoundation gets them (its errors are bare numbers)
struct ArchiveProblemTests {
    func file(_ bytes: [UInt8], _ name: String = "ghost.nar") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("archive-\(UUID().uuidString)-\(name)")
        try Data(bytes).write(to: url)
        return url
    }

    /// A minimal valid zip: no entries, just the end record
    let emptyZip: [UInt8] = [0x50, 0x4B, 0x05, 0x06] + Array(repeating: 0, count: 18)

    @Test func wholeZipsPass() throws {
        #expect(GhostImporter.archiveProblem(at: try file(emptyZip)) == nil)
        // With a comment after the end record
        #expect(GhostImporter.archiveProblem(at: try file(Array(emptyZip.dropLast(2)) + [5, 0] + Array("hello".utf8))) == nil)
    }

    @Test func cutShortAndOtherFormatsAreExplained() throws {
        // A zip whose end is missing (a download cut short): ZIPFoundation's "error 13"
        let truncated = [0x50, 0x4B, 0x03, 0x04] + Array(repeating: UInt8(7), count: 100)
        #expect(GhostImporter.archiveProblem(at: try file(truncated))?.contains("incomplete") == true)
        #expect(GhostImporter.archiveProblem(at: try file([]))?.contains("empty") == true)
        #expect(GhostImporter.archiveProblem(at: try file([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]))?.contains("RAR") == true)
        #expect(GhostImporter.archiveProblem(at: try file([0x1F, 0x09] + Array("-lh5-".utf8)))?.contains("LZH") == true)
        #expect(GhostImporter.archiveProblem(at: try file(Array("<html>".utf8)))?.contains("web page") == true)
    }
}

/// Archives made on Windows, as ZIPFoundation unpacks them (Quiet conversation over tea, balloons)
struct WindowsPathTests {
    @Test func backslashNamesBecomeFolders() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("winpaths-\(UUID().uuidString)")
        try fm.createDirectory(at: dir.appendingPathComponent("shell\\"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("shell\\master\\"), withIntermediateDirectories: true)
        try Data("img".utf8).write(to: dir.appendingPathComponent("shell\\master\\surface0.png"))
        try Data("dic".utf8).write(to: dir.appendingPathComponent("ghost\\master\\boot.dic"))
        try Data("txt".utf8).write(to: dir.appendingPathComponent("install.txt"))
        GhostImporter.fixWindowsPaths(in: dir)
        #expect(try String(contentsOf: dir.appendingPathComponent("shell/master/surface0.png"), encoding: .utf8) == "img")
        #expect(try String(contentsOf: dir.appendingPathComponent("ghost/master/boot.dic"), encoding: .utf8) == "dic")
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("install.txt").path))
        // Nothing with a backslash is left
        let left = try fm.contentsOfDirectory(atPath: dir.path)
        #expect(left.sorted() == ["ghost", "install.txt", "shell"])
    }
}

/// Lines read from YAYA dictionaries for the widget: only what the widget can say
struct YayaLineTests {
    func lines(_ text: String) -> [String] {
        GhostImporter().parseTextForDialogues(text).map { $0.charA_text + "|" + $0.charB_text }
    }

    @Test func aStringsClosingQuoteIsntSaid() {
        let said = lines("OnTalk\n{\n\t'\\0\\s[0]Hello there.\\1\\s[10]Hi.'\n}")
        #expect(said.count == 1)
        #expect(said.first?.hasSuffix("Hi.") == true, "\(said)")
    }

    @Test func embedsTheWidgetKnowsBecomeVariables() {
        let said = lines("\t\"\\0%(username), it's %(hour12) o'clock. %(charname(1))!\"")
        #expect(said.first?.contains("%username") == true && said.first?.contains("%hour") == true && said.first?.contains("%keroname") == true, "\(said)")
    }

    @Test func linesOnlyTheEngineCanSayAreLeftOut() {
        #expect(lines("\t'\\0%(reference[0]) headlines.'").isEmpty)
        #expect(lines("\t'\\0Eval Result = ' + JOIN(_result,',')").isEmpty)
        #expect(lines("\t'\\0'\n\t\"\\0\\s[0]23\"").isEmpty)
        // A reaction made only of dots still counts
        #expect(lines("\t'\\0\\s[4]……。'").count == 1)
    }
}

/// Where a package's ghost starts, however deep the archive wraps it
struct PackageRootTests {
    func folder(_ files: [String]) throws -> URL {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("root-\(UUID().uuidString)")
        for file in files {
            let url = dir.appendingPathComponent(file)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
        return dir
    }

    @Test func aSingleWrapperFolderIsOpened() throws {
        let dir = try folder(["Pack/install.txt", "Pack/ghost/master/descript.txt"])
        #expect(GhostImporter().findPackageRoot(dir).lastPathComponent == "Pack")
    }

    @Test func aRepositoryZipFindsTheGhostInside() throws {
        // Elsen's GitHub zip: Elsen-main/{README.md, Updates/Elsen/{install.txt, ghost/, shell/}}
        let dir = try folder(["Elsen-main/README.md", "Elsen-main/Updates/Elsen/install.txt",
                              "Elsen-main/Updates/Elsen/ghost/master/descript.txt", "Elsen-main/Updates/Elsen/shell/master/surface0.png"])
        #expect(GhostImporter().findPackageRoot(dir).path.hasSuffix("Elsen-main/Updates/Elsen"))
    }

    @Test func aPackageAtTheTopStaysThere() throws {
        let dir = try folder(["install.txt", "ghost/master/descript.txt", "extras/install.txt", "extras/ghost/x.txt"])
        #expect(GhostImporter().findPackageRoot(dir).standardizedFileURL == dir.standardizedFileURL)
    }
}

/// Shells that draw their picture with SERIKO animations (balloons): the frames that show on their own become part
/// of the surface
struct AnimationStillTests {
    func shell(_ surfaces: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("anim-shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(surfaces.utf8).write(to: dir.appendingPathComponent("surfaces.txt"))
        return dir
    }

    @Test func alwaysAndRunonceAnimationsGiveTheirFirstDrawnFrame() throws {
        let dir = try shell("""
            surface0
            {
            \telement0,overlay,body.png,0,0
            \tanimation1.interval,always
            \tanimation1.pattern0,overlay,5,100,10,-2
            \tanimation1.pattern1,overlay,5,100,10,0
            \tanimation2.interval,random,4
            \tanimation2.pattern0,overlay,6,0,0,0
            \t\tanimation3.interval,runonce
            \t\tanimation3.pattern0,parallelstop,(1,2)
            \t\tanimation3.pattern1,overlay,7,0,3,4
            \tanimation3.collisionex0,Part,region,mask.png,0,0,0
            \t9interval,always
            \t9pattern0,8,0,overlay,1,1
            \tanimation5.interval,runonce
            \tanimation5.pattern0,base,9,0,0,0
            \tanimation4.interval,talk,3
            \tanimation4.pattern0,overlay,-1,0,0,0
            }
            """)
        let stills = GhostImporter().animationStills(in: dir)[0] ?? []
        #expect(stills.map(\.surface) == [5, 7, 8])
        #expect(stills.map(\.x) == [10, 3, 1] && stills.map(\.y) == [-2, 4, 1])
    }

    #if canImport(UIKit)
    @Test func stillFramesAreDrawnOverTheSurface() throws {
        let dir = try shell("surface0\n{\nanimation1.interval,always\nanimation1.pattern0,overlay,5,0,2,3\n}\n")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("anim-out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let base = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image { _ in }
        let red = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4), format: format).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        try base.pngData()?.write(to: out.appendingPathComponent("surface0.png"))
        try red.pngData()?.write(to: out.appendingPathComponent("surface5.png"))
        let importer = GhostImporter()
        importer.composeAnimationStills(importer.serikoShell(in: dir), to: out)
        // The surface as it was, for the stage
        #expect(FileManager.default.fileExists(atPath: out.appendingPathComponent("stage/surface0.png").path))
        let composed = try #require(UIImage(contentsOfFile: out.appendingPathComponent("surface0.png").path)?.cgImage)
        #expect(composed.width == 20 && composed.height == 20)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(composed, in: CGRect(x: -x, y: -(composed.height - 1 - y), width: composed.width, height: composed.height))
            return ctx.data!.load(fromByteOffset: 3, as: UInt8.self)
        }
        #expect(alpha(3, 4) == 255)   // inside the frame at (2, 3)
        #expect(alpha(15, 15) == 0)   // outside it
    }
    #endif
}

/// SERIKO animations read for the stage (Stage_Plan.md phase A)
struct SerikoParseTests {
    func parse(_ text: String) -> SerikoShell {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seriko-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: dir.appendingPathComponent("surfaces.txt"))
        return GhostImporter().serikoShell(in: dir)
    }

    @Test func bothSyntaxesAppendsAndControls() {
        let shell = parse("""
            surface0,3
            {
            animation1.interval,sometimes
            animation1.pattern0,overlay,1002,0,0,0
            animation1.pattern1,overlay,1001,100-150,5,-2
            animation1.pattern2,overlay,-1,50,0,0
            animation2.interval,talk,6
            animation2.pattern0,alternativestart,(3,4)
            animation9.option,exclusive
            1interval,random,4
            1pattern0,0102,7,overlay,191,250
            }
            surface.append0
            {
            animation5.interval,runonce+always
            animation5.pattern0,move,0,15,0,-1
            5pattern1,-1,0,start,[6.7]
            }
            """)
        let zero = shell.animations(for: 0)
        #expect(zero.map(\.id) == [1, 2, 5])
        // The old line for animation 1 comes later in the file: its interval wins, its pattern joins
        #expect(zero[0].intervals == ["random"] && zero[0].argument == 4)
        #expect(zero[0].patterns.count == 4)
        let blink = zero[0].patterns.filter { $0.surface == 1001 }.first
        #expect(blink?.waitMin == 100 && blink?.waitMax == 150 && blink?.x == 5 && blink?.y == -2)
        let old = zero[0].patterns.first { $0.surface == 102 }
        #expect(old?.method == "overlay" && old?.waitMin == 70 && old?.x == 191)
        #expect(zero[1].plays("talk") && zero[1].argument == 6 && zero[1].patterns.first?.targets == [3, 4])
        #expect(zero[2].intervals == ["runonce", "always"])
        #expect(zero[2].patterns.map(\.method) == ["move", "start"] && zero[2].patterns.last?.targets == [6, 7])
        // surface.append applies only to the surfaces it names
        #expect(shell.animations(for: 3).map(\.id) == [1, 2])
    }

    @Test func optionsInBothSyntaxes() {
        let shell = parse("""
            surface0
            {
            3interval,rarely
            3option,exclusive
            3pattern0,0108,10,base
            animation4.interval,sometimes
            animation4.option,Exclusive
            animation4.pattern0,overlay,1002,0,0,0
            animation5.interval,always
            animation5.pattern0,overlay,1003,0,0,0
            }
            """)
        #expect(shell.animations(for: 0).map(\.isExclusive) == [true, true, false])
    }

    @Test func theWidgetWearsTheDefaultParts() {
        let shell = SerikoShell(surfaces: ["0": [
            SerikoAnimation(id: 350, intervals: ["bind"], argument: nil, patterns: [
                SerikoPattern(index: 0, method: "overlay", surface: 8000, waitMin: 0, waitMax: 0, x: 1, y: 2),
                SerikoPattern(index: 1, method: "overlay", surface: 8001, waitMin: 0, waitMax: 0, x: 0, y: 0)]),
            SerikoAnimation(id: 351, intervals: ["bind"], argument: nil, patterns: [
                SerikoPattern(index: 0, method: "overlay", surface: 9000, waitMin: 0, waitMax: 0, x: 0, y: 0)]),
        ]])
        #expect(GhostImporter.animationStills(shell)[0] == nil)
        #expect(GhostImporter.animationStills(shell, worn: [350])[0]?.map(\.surface) == [8000, 8001])
    }

    @Test func surfaceAliasesPickOneOfTheirSurfaces() {
        let aliases = SurfaceAliases.parse("""
            sakura.surface.alias
            {
            5,[5,50]
            //10,[99]
            1,[3]
            }
            kero.surface.alias{
            403,[403,405]
            }
            char2.surface.alias
            {
            7,[70]
            }
            surface0
            {
            1,[2]
            }
            """)
        #expect(aliases.characters["0"] == ["5": [5, 50], "1": [3]])
        #expect(aliases.characters["1"] == ["403": [403, 405]] && aliases.characters["2"] == ["7": [70]])
        #expect(aliases.resolve(5, character: 0, random: { $0 - 1 }) == 50)
        #expect(aliases.resolve(1, character: 0) == 3 && aliases.resolve(1, character: 1) == 1)
        #expect(aliases.resolve(name: "surface1", character: 0) == "surface3")
    }

    @Test func theOldestShellsKeepEachSurfacesAnimationsInAFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seriko-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("0interval,runonce\r\n0option,exclusive\r\n0pattern0,750,1,base\r\n// note\r\n".utf8)
            .write(to: dir.appendingPathComponent("surface7a.txt"))
        try Data("surface7\n{\n1interval,sometimes\n1pattern0,0102,7,overlay,1,2\n}\n".utf8)
            .write(to: dir.appendingPathComponent("surfaces.txt"))
        let seven = GhostImporter().serikoShell(in: dir).animations(for: 7)
        #expect(seven.map(\.id) == [0, 1])
        #expect(seven.first?.isExclusive == true && seven.first?.patterns.first?.surface == 750)
    }
}

/// Kawari's quotes: text in them is shown without them, as Kawari does
struct KawariQuoteTests {
    @Test func quotedTextIsShownWithoutItsQuotes() {
        #expect(GhostImporter.unquotedKawari(#"\0"Hello, there." I said."#) == #"\0Hello, there. I said."#)
        #expect(GhostImporter.unquotedKawari(#"" CASA ""#) == " CASA ")
        #expect(GhostImporter.unquotedKawari(#""a \"quote\" and a \\ backslash""#) == #"a "quote" and a \ backslash"#)
        // Quotes in scripts are the script's
        #expect(GhostImporter.unquotedKawari(#"$(set temp "a,b")"x, y""#) == #"$(set temp "a,b")x, y"#)
    }

    @Test func aQuotedCommaDoesntSplitTheEntry() {
        let importer = GhostImporter()
        let entries = importer.parseDictionaryEntries("talk : \\0\"Well, hi.\"\\e,\\0Bye.\\e\n")
        #expect(entries["talk"] == [#"\0Well, hi.\e"#, #"\0Bye.\e"#])
    }
}

