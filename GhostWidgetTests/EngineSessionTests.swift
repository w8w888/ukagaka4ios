import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// Engine output played as widget lines (SakuraScript), and GhostEngineSession running a small Satori ghost written
/// here: installed from a package, greeting, talking, reacting to a tap, answering a choice, and the crash guard.
@Suite(.serialized)
struct EngineSessionTests {
    // MARK: SakuraScript from engines

    @Test func engineScriptsBecomeLinesWithTheirChoicesWhole() {
        let script = SakuraScript.prepareEngineScript(#"\0\s[5]Love \_u[0x2764]\n\__q[OnTalkRateChange,60]1m\__q \q[Yes,LikeBugs,a]\e"#)
        #expect(script.contains("Love ❤"))
        let line = SakuraScript.conversation(script, keepChoiceArguments: true)
        #expect(line.charA_text.contains("Love ❤"))
        #expect(line.choices == [GhostChoice(label: "1m", id: "1m\u{1}OnTalkRateChange\u{1}60"),
                                 GhostChoice(label: "Yes", id: "Yes\u{1}LikeBugs\u{1}a")])
        // Dictionary lines keep plain ids
        #expect(SakuraScript.conversation(#"\0Hi\q[Yes,LikeBugs,a]"#).choices == [GhostChoice(label: "Yes", id: "LikeBugs")])
    }

    // MARK: A Satori ghost

    /// A package with a tiny Satori ghost (UTF-8): a greeting, random talk, a head reaction that asks a question
    func satoriPackage(talks: Bool = true) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("engine-ghost-\(UUID().uuidString)")
        let master = root.appendingPathComponent("ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        let files = [
            "descript.txt": "charset,UTF-8\r\nname,Tester\r\nsakura.name,Tess\r\nkero.name,Kit\r\nshiori,satori.dll\r\n",
            "satori_bootconf.txt": "is_utf8_all,true\r\n",
            "satori_conf.txt": "＊初期化\r\n＄喋り間隔\t60\r\n",
            "dic_test.txt": """
                ＊OnBoot
                Hello from the engine.

                ＊
                A random talk.

                ＊0Headつつかれ
                Ouch, my head!
                ＿Yes
                ＿No

                ＊Yes
                You said yes.

                ＊OnGhostChanged
                Taking over from （Ｒ０）.
                """.replacingOccurrences(of: "\n", with: "\r\n")
                .replacingOccurrences(of: talks ? "\u{0}" : "＊\r\nA random talk.\r\n", with: ""),
        ]
        for (name, text) in files { try Data(text.utf8).write(to: master.appendingPathComponent(name)) }
        return root
    }

    func installed(talks: Bool = true) throws -> (group: URL, defaults: UserDefaults) {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("engine-group-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "engine-tests-\(UUID().uuidString)")!
        #expect(try GhostEngineSession.install(from: try satoriPackage(talks: talks), ghost: "Tester", groupURL: group, defaults: defaults) == "satori")
        return (group, defaults)
    }

    /// Everything a line says, whoever says it
    func said(_ line: GhostConversation?) -> String { (line?.charA_text ?? "") + (line?.charB_text ?? "") }

    @Test func theStagesLastLineIsKeptForTheWidget() {
        let defaults = UserDefaults(suiteName: "engine-tests-\(UUID().uuidString)")!
        var line = SakuraScript.conversation(#"\0\s[5]Hello.\1Hi.\q[Yes,OnYes]"#)
        #expect(line.choices?.isEmpty == false)
        let date = Date(timeIntervalSince1970: 1_000_000)
        GhostEngineSession.setStageLine(line, ghost: "Tester", at: date, defaults: defaults)
        let kept = GhostEngineSession.stageLine("Tester", defaults: defaults)
        line.choices = nil
        #expect(kept?.line == line)
        #expect(kept?.date == date)
        GhostEngineSession.setStageLine(nil, ghost: "Tester", defaults: defaults)
        #expect(GhostEngineSession.stageLine("Tester", defaults: defaults) == nil)
    }

    @Test func anEnglishEditionRunsFromItsOwnFolder() throws {
        let (group, _) = try installed()
        let original = group.appendingPathComponent("Ghosts/Tester/master")
        try Data("saved".utf8).write(to: original.appendingPathComponent("satori_savedata.txt"))
        // The English edition: the package's ghost/master with a translated dictionary
        let master = try satoriPackage().appendingPathComponent("ghost/master")
        try Data("＊OnBoot\r\nHello in English.\r\n".utf8).write(to: master.appendingPathComponent("dic_test.txt"))
        try GhostEngineSession.installEnglish(from: master, ghost: "Tester", shared: ["satori_savedata.txt"], groupURL: group)
        #expect(GhostEngineSession.folder(for: "Tester", groupURL: group, language: "en")?.lastPathComponent == GhostEngineSession.englishFolder)
        #expect(GhostEngineSession.folder(for: "Tester", groupURL: group, language: "original")?.lastPathComponent == "master")
        let english = group.appendingPathComponent("Ghosts/Tester/\(GhostEngineSession.englishFolder)")
        #expect(try String(contentsOf: english.appendingPathComponent("dic_test.txt"), encoding: .utf8).contains("Hello in English."))
        // What the ghost saves is one file for both: a link to the original's
        let shared = english.appendingPathComponent("satori_savedata.txt")
        #expect((try FileManager.default.attributesOfItem(atPath: shared.path))[.type] as? FileAttributeType == .typeSymbolicLink)
        #expect(try String(contentsOf: shared, encoding: .utf8) == "saved")
        #expect(GhostEngineSession.editionInfo("shared,a.txt\nshared,sub\\b.txt\ntranslator,Someone\nversion,2").shared == ["a.txt", "sub/b.txt"])
    }

    @Test func aSatoriGhostPlaysThroughItsEngine() throws {
        let (group, defaults) = try installed()
        #expect(GhostEngineSession.isActive("Tester", defaults: defaults, groupURL: group))
        let session = GhostEngineSession(ghost: "Tester", defaults: defaults, groupURL: group)
        #expect(said(session.greeting(firstTime: false)).contains("Hello from the engine."))
        #expect(said(session.talk()).contains("A random talk."))
        // While loaded, the running mark holds this process
        #expect(defaults.object(forKey: GhostEngineSession.runningKey("Tester")) as? Int == Int(getpid()))
        let reaction = try #require(session.reaction(to: "0.Head"))
        #expect(said(reaction).contains("Ouch, my head!"))
        let yes = try #require(reaction.choices?.first { $0.label == "Yes" })
        #expect(said(session.answer(yes.id)).contains("You said yes."))
        session.close()
        #expect(defaults.object(forKey: GhostEngineSession.runningKey("Tester")) == nil)
    }

    @Test func aGhostWithNoTalkRestsUntilAChoice() throws {
        let (group, defaults) = try installed(talks: false)
        let now = Date()
        let session = GhostEngineSession(ghost: "Tester", defaults: defaults, groupURL: group)
        defer { session.close() }
        #expect(session.talk(now: now) == nil)
        let until = try #require(defaults.object(forKey: GhostEngineSession.quietKey("Tester")) as? Date)
        #expect(abs(until.timeIntervalSince(now) - GhostEngineSession.quietPause) < 1)
        // Resting: not asked (no time spent), until a choice might have changed things
        let started = Date()
        #expect(session.talk(now: now.addingTimeInterval(60)) == nil)
        #expect(Date().timeIntervalSince(started) < 0.2)
        let reaction = try #require(session.reaction(to: "0.Head"))
        _ = session.answer(try #require(reaction.choices?.first).id)
        #expect(defaults.object(forKey: GhostEngineSession.quietKey("Tester")) == nil)
    }

    @Test func aCrashOnTheLastRunTurnsTheEngineOff() throws {
        let (group, defaults) = try installed()
        // Another process left its mark: it died with the engine loaded
        defaults.set(Int(getpid()) + 1, forKey: GhostEngineSession.runningKey("Tester"))
        #expect(!GhostEngineSession.isActive("Tester", defaults: defaults, groupURL: group))
        #expect(defaults.bool(forKey: GhostEngineSession.crashedKey("Tester")))
        // Installing the ghost again gives it a fresh start
        try GhostEngineSession.install(from: try satoriPackage(), ghost: "Tester", groupURL: group, defaults: defaults)
        #expect(GhostEngineSession.isActive("Tester", defaults: defaults, groupURL: group))
    }

    @Test func kawari7GhostsAreConvertedAndOthersNotKept() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("engine-group-\(UUID().uuidString)")
        func package(_ files: [String: String]) throws -> URL {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("engine-ghost-\(UUID().uuidString)")
            let master = root.appendingPathComponent("ghost/master")
            try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
            for (name, text) in files { try Data(text.utf8).write(to: master.appendingPathComponent(name)) }
            return root
        }
        // Kawari 7: kept, with a kawarirc.kis made from its kawari.ini
        let old = try package(["descript.txt": "shiori,shiori.dll\r\n", "kawari.ini": "dict : dict.txt\r\n", "dict.txt": "sentence : \\0Hi\\e\r\n"])
        #expect(try GhostEngineSession.install(from: old, ghost: "Old", groupURL: group, defaults: nil) == "kawari")
        let folder = try #require(GhostEngineSession.folder(for: "Old", groupURL: group))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("kawarirc.kis").path))
        // No engine of ours (Misaka): not kept
        let misaka = try package(["descript.txt": "shiori,misaka.dll\r\n"])
        #expect(try GhostEngineSession.install(from: misaka, ghost: "Misaka", groupURL: group, defaults: nil) == nil)
        #expect(!GhostEngineSession.isActive("Misaka", defaults: nil, groupURL: group))
    }
}

/// Engine lines in English from the translation cache (EngineTranslation), and the engine switch
@Suite(.serialized)
struct EngineTranslationTests {
    func group(cache: [String: String]) throws -> URL {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("translation-group-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: group.appendingPathComponent("Ghosts/Tester"), withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: group.appendingPathComponent(EngineTranslation.cacheFile))
        return group
    }

    @Test func linesAreTranslatedPieceByPieceOrNoted() throws {
        let group = try group(cache: ["こんにちは": "Hello", "はい": "Yes"])
        var translation = try #require(EngineTranslation(ghost: "Tester", groupURL: group, language: "en"))
        let line = SakuraScript.conversation(#"\0\s[5]こんにちは\nOK!\q[はい,OnYes]"#, keepChoiceArguments: true)
        let translated = translation.english(line)
        let english = try #require(translated)
        #expect(english.charA_text == "[SURF:surface5]Hello\nOK!")
        // The label is translated; the id still holds what the engine needs
        #expect(english.choices == [GhostChoice(label: "Yes", id: "はい\u{1}OnYes")])
        // A piece the cache doesn't have: no line, and the piece is pending for the app to translate
        let partly = translation.english(SakuraScript.conversation(#"\0こんにちは\n元気？"#))
        #expect(partly == nil)
        translation.savePending()
        #expect(EngineTranslation.pending(ghost: "Tester", groupURL: group) == ["元気？"])
        // English lines need nothing
        let alreadyEnglish = translation.english(SakuraScript.conversation(#"\0Good evening."#))
        #expect(alreadyEnglish?.charA_text == "Good evening.")
        EngineTranslation.clearPending(ghost: "Tester", groupURL: group)
        #expect(EngineTranslation.pending(ghost: "Tester", groupURL: group).isEmpty)
        // Only in English
        #expect(EngineTranslation(ghost: "Tester", groupURL: group, language: "original") == nil)
    }

    @Test func theEngineCanBeTurnedOff() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("engine-group-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "engine-tests-\(UUID().uuidString)")!
        try GhostEngineSession.install(from: try EngineSessionTests().satoriPackage(), ghost: "Tester", groupURL: group, defaults: defaults)
        #expect(GhostEngineSession.engineName(for: "Tester", groupURL: group) == "Satori")
        #expect(GhostEngineSession.isActive("Tester", defaults: defaults, groupURL: group))
        defaults.set(true, forKey: GhostEngineSession.offKey("Tester"))
        #expect(!GhostEngineSession.isActive("Tester", defaults: defaults, groupURL: group))
    }
}

/// SakuraScript timing and links (Engine_Plan phase 7)
struct SakuraScriptTimingAndLinkTests {
    @Test func waitsBecomeMarkersOutsideQuickSections() {
        let line = SakuraScript.conversation(#"\0Hello.\w8 There.\_w[500]\_q\w9Menu\_q\__w[clear]"#)
        #expect(line.charA_text == "Hello.[WAIT:400] There.[WAIT:500]Menu")
        let (seconds, text) = SakuraScript.waits(in: line.charA_text)
        #expect(abs(seconds - 0.9) < 0.001 && text == "Hello. There.Menu")
        #expect(SakuraScript.visibleText(line.charA_text) == "Hello.There.Menu")
    }

    @Test func linksBecomeChoicesThatOpenThePage() {
        let line = SakuraScript.conversation(#"\0Here.\![open,browser,https://www.example.com/page]\j[http://ukagaka.org]\j[OnOther]"#)
        #expect(line.choices == [GhostChoice(label: "🔗 example.com", id: "https://www.example.com/page"),
                                 GhostChoice(label: "🔗 ukagaka.org", id: "http://ukagaka.org")])
        #expect(line.choices.map { $0.allSatisfy(SakuraScript.isLink) } == true)
        #expect(!SakuraScript.isLink(GhostChoice(label: "Yes", id: "OnYes")))
    }

    @Test func anchorsKeepTheirWordsAndBecomeChoices() {
        let script = #"\0Read \_a[OnNews]the news\_a or \_a[https://example.com]this\_a.\_a[Memo,7]a \s[5]memo\_a"#
        let imported = SakuraScript.conversation(script)
        #expect(imported.charA_text == "Read the news or this.a [SURF:surface5]memo")
        #expect(imported.choices == [GhostChoice(label: "the news", id: "OnNews"), GhostChoice(label: "🔗 this", id: "https://example.com"),
                                     GhostChoice(label: "a memo", id: "Memo")])
        // From the engine, the anchor's text, id and arguments go back to OnAnchorSelect
        let engine = SakuraScript.conversation(script, keepChoiceArguments: true)
        let s = SakuraScript.choiceSeparator
        #expect(engine.choices?.last?.id == SakuraScript.anchorPrefix + "a memo\(s)Memo\(s)7")
        #expect(engine.choices?[1].id == "https://example.com")
    }
}

/// SakuraScript fonts (\f, Engine_Plan phase 7)
struct SakuraScriptFontTests {
    @Test func fontTagsBecomeMarkersAndRuns() {
        let line = SakuraScript.conversation(#"\0\f[bold,1]Summary\f[bold,0] of \f[color,255,0,0]red\f[default] text"#)
        #expect(line.charA_text == "[FONT:bold,1]Summary[FONT:bold,0] of [FONT:color,255,0,0]red[FONT:default] text")
        #expect(SakuraScript.visibleText(line.charA_text) == "Summaryofredtext")
        let runs = FontStyle.runs(line.charA_text)
        #expect(runs.map(\.text) == ["Summary", " of ", "red", " text"])
        #expect(runs[0].style.bold && !runs[1].style.bold)
        #expect(runs[2].style.color == "#FF0000" && runs[3].style == FontStyle())
    }

    @Test func stylesReadEveryFormSSPWrites() {
        var style = FontStyle()
        style.apply("color,#00ff00"); #expect(style.color == "#00FF00")
        style.apply("color,navy"); #expect(style.color == "#000080")
        style.apply("color,disable"); #expect(style.color == "#808080")
        style.apply("color,default"); #expect(style.color == nil)
        style.apply("height,24"); #expect(style.scale == 2)
        style.apply("height,+6"); #expect(style.scale == 1.5)
        style.apply("height,50%"); #expect(style.scale == 0.5)
        style.apply("height,default"); #expect(style.scale == nil)
        style.apply("italic,true"); style.apply("underline,1"); style.apply("strike,1"); style.apply("align,center")
        #expect(style.italic && style.underline && style.strike)
        // A style written as one marker reads back the same
        style.apply("color,1,2,3"); style.apply("height,6")
        var copy = FontStyle()
        copy.apply(String(style.marker.dropFirst(6).dropLast()))
        #expect(copy == style)
    }

    @Test func fontMarkersTakeNoRoomOnAPage() {
        let box = BalloonLayout.TextBox(width: 120, height: 60, fontSize: 12)
        let plain = Array(repeating: "The beaver builds a dam.", count: 3).joined(separator: " ")
        let styled = plain.replacingOccurrences(of: "beaver", with: "[FONT:bold,1]beaver[FONT:bold,0]")
        let pages = BalloonLayout.pages(styled, in: box)
        #expect(pages.map(FontStyle.plain) == BalloonLayout.pages(plain, in: box))
        #expect(pages.joined(separator: " ") == styled)
        // Markers with no text after them go with the next page rather than making an empty one
        #expect(BalloonLayout.pages("[FONT:bold,1]", in: box) == [""])
    }
}

/// SakuraScript balloon changes (\b, Engine_Plan phase 7)
struct SakuraScriptBalloonTests {
    @Test func balloonChangesBecomeMarkers() {
        let line = SakuraScript.conversation(#"\0\b[2]A long menu\1\b4Small\0\b[-1]\b[6,--fallback=2]Again"#)
        #expect(line.charA_text == "[BALLOON:2]A long menu [BALLOON:6]Again")
        #expect(line.charB_text == "[BALLOON:4]Small")
        #expect(SakuraScript.visibleText(line.charB_text) == "Small")
        let (id, text) = SakuraScript.balloon(in: line.charA_text)
        #expect(id == 6 && text == "A long menu Again")
        #expect(SakuraScript.balloon(in: "Plain").id == nil)
    }

    @Test func numberedBalloonImagesAreKeptBySide() {
        #expect(BalloonImporter.variantKey("balloons2.png") == "balloonsakura2")
        #expect(BalloonImporter.variantKey("balloonk4.jpg") == "balloonkero4")
        // 0 is the usual balloon, and there's a limit
        #expect(BalloonImporter.variantKey("balloons0.png") == nil)
        #expect(BalloonImporter.variantKey("balloons3.png") == "balloonsakura3")  // balloon 2 facing right
        #expect(BalloonImporter.variantKey("balloons22.png") == nil)
        #expect(BalloonImporter.variantKey("balloonc2.png") == nil)
        #expect(BalloonImporter.variantKey("balloons2s.txt") == nil)
    }
}

/// Hidden balloons, gaps and quick sections (todo.md)
struct SakuraScriptExtrasTests {
    @Test func longPausesSplitAPageIntoBeats() {
        let beats = SakuraScript.beats("Well[WAIT:200]...[WAIT:1000] you see,[WAIT:300][WAIT:400] it's [FONT:bold,1]this.[WAIT:50]",
                                       beatPause: 0.6, maxPause: 8)
        #expect(beats.map(\.shown) == ["Well...", "Well... you see,", "Well... you see, it's [FONT:bold,1]this."])
        #expect(beats.map(\.added) == ["Well...", " you see,", " it's this."])
        #expect(beats.map(\.wait) == [1.2, 0.7, 0.05])
        // No long pause, or nothing after it: one beat
        #expect(SakuraScript.beats("Hello.[WAIT:2000]", beatPause: 0.6, maxPause: 8).count == 1)
        #expect(SakuraScript.beats("A[WAIT:9000]B[WAIT:9000]C", beatPause: 0.6, maxPause: 8).map(\.shown) == ["A", "ABC"])
    }

    @Test func charactersBeyondTheMainTwoKeepTheirTurns() {
        let line = SakuraScript.conversation(#"\0\s[0]Hi.\p[2]\s[200]I'm third.\1Hello.\p[0]Back."#)
        #expect(line.orderedTurns.map(\.character) == [0, 2, 1, 0])
        #expect(line.orderedTurns[1].text == "[SURF:surface200]I'm third.")
        #expect(line.charA_text == "[SURF:surface0]Hi. Back.")
        #expect(SakuraScript.script(from: line).contains(#"\p[2]\s[200]I'm third."#))
    }

    @Test func aHiddenBalloonsWordsArentShown() {
        let line = SakuraScript.conversation(#"\0\s[3]\b[-1]Unseen\1Seen\0\b[2]Back"#)
        #expect(SakuraScript.visibleText(line.charA_text) == "Back")
        #expect(line.turns?.last?.text == "[BALLOON:2]Back")
        #expect(line.charB_text == "Seen")
    }

    @Test func halfLineBreaksAreGapsDrawnAsShortLines() {
        let line = SakuraScript.conversation(#"\0Title\n\n[half]Body\n[150]End"#)
        #expect(line.charA_text == "Title\n[GAP:50]Body[GAP:150]End")
        #expect(FontStyle.plain(line.charA_text) == "Title\n\nBody\nEnd")
        let runs = FontStyle.runs(line.charA_text)
        #expect(runs.map(\.text) == ["Title\n", "\n", "Body", "\n", "End"])
        #expect(runs[1].style.scale == 0.5 && runs[3].style.scale == 1.5 && runs[2].style.scale == nil)
        // A gap is a line break when pages are cut
        let box = BalloonLayout.TextBox(width: 120, height: 30, fontSize: 12)
        #expect(BalloonLayout.pages("One[GAP:50]Two[GAP:50]Three", in: box).count == 2)
    }

    @Test func quickSectionsWrittenLongSkipTheirWaits() {
        let line = SakuraScript.conversation(#"\0\![quicksection,true]A\w9B\![quicksection,false]C\w2"#)
        #expect(line.charA_text == "ABC[WAIT:100]")
    }
}

/// A ghost's engine on the stage, and the widget keeping its hands off meanwhile (Stage_Plan.md phase D)
@MainActor
@Suite(.serialized)
struct EngineBrainTests {
    let sessions = EngineSessionTests()

    @Test func aGhostSwitchedToComesOnItsOwnWay() async throws {
        let (group, defaults) = try sessions.installed()
        defaults.set(true, forKey: "firstBootPlayed.Tester")
        let brain = try #require(EngineBrain(ghost: "Tester", defaults: defaults, groupURL: group))
        // OnGhostChanged, which it answers
        let changed = try #require(await brain.boot(instead: StageBoot(event: "OnGhostChanged", references: ["Mayura", "", "Mayura"])))
        #expect(changed.contains("Taking over from Mayura."))
        _ = await brain.close(showGoodbye: false)
        // OnGhostCalled, which it doesn't: its usual greeting
        let brain2 = try #require(EngineBrain(ghost: "Tester", defaults: defaults, groupURL: group))
        let called = try #require(await brain2.boot(instead: StageBoot(event: "OnGhostCalled", references: ["Mayura", "", "Mayura"])))
        #expect(called.contains("Hello from the engine."))
        _ = await brain2.close(showGoodbye: false)
    }

    @Test func theStageRunsTheEngineAndHandsItBack() async throws {
        let (group, defaults) = try sessions.installed()
        let brain = try #require(EngineBrain(ghost: "Tester", defaults: defaults, groupURL: group))
        #expect(try #require(await brain.boot(instead: nil)).contains("Hello from the engine."))
        // Held: the widget sees the lease and the running mark
        #expect(GhostEngineSession.leaseExpiry("Tester", defaults: defaults) != nil)
        #expect(defaults.object(forKey: EngineBrain.runningKey("Tester")) != nil)
        // A tap and its question, answered
        let reaction = try #require(await brain.tap(character: 0, part: "Head"))
        #expect(reaction.contains("Ouch, my head!"))
        let yes = try #require(ScriptToken.tokens(reaction).compactMap { token -> StageLink? in
            if case .choice(let label, let id, let args) = token, label == "Yes" { return .choice(label: label, id: id, arguments: args) }
            return nil
        }.first)
        #expect(try #require(await brain.choose(yes)).contains("You said yes."))
        // Satori talks every 60 seconds of the clock
        var talk: String?
        for second in 0..<75 where talk == nil { talk = await brain.tick(canTalk: true, now: Date().addingTimeInterval(Double(second))) }
        #expect(talk?.contains("A random talk.") == true)
        _ = await brain.close(showGoodbye: false)
        #expect(GhostEngineSession.leaseExpiry("Tester", defaults: defaults) == nil)
        #expect(defaults.object(forKey: EngineBrain.runningKey("Tester")) == nil)
        // Handed back: the widget's own session loads it again
        let widget = GhostEngineSession(ghost: "Tester", defaults: defaults, groupURL: group)
        #expect(sessions.said(widget.talk()).contains("A random talk."))
        widget.close()
    }

    @Test func aGhostWithoutAnEngineUsesItsLines() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("no-engine-\(UUID().uuidString)")
        #expect(EngineBrain(ghost: "Nobody", defaults: UserDefaults(suiteName: "nb-\(UUID().uuidString)"), groupURL: group) == nil)
    }

    @Test func oneEndWithTheEngineLoadedIsForgivenTwoTurnItOff() throws {
        let (group, defaults) = try sessions.installed()
        // As if the app had been stopped with the engine loaded
        defaults.set(true, forKey: EngineBrain.runningKey("Tester"))
        #expect(EngineBrain(ghost: "Tester", defaults: defaults, groupURL: group) != nil)
        defaults.set(true, forKey: EngineBrain.runningKey("Tester"))
        #expect(EngineBrain(ghost: "Tester", defaults: defaults, groupURL: group) == nil)
        #expect(defaults.bool(forKey: GhostEngineSession.crashedKey("Tester")))
    }

    @Test func leasesExpire() {
        let defaults = UserDefaults(suiteName: "lease-\(UUID().uuidString)")!
        let now = Date()
        GhostEngineSession.setLease("Tester", until: now.addingTimeInterval(30), defaults: defaults)
        #expect(GhostEngineSession.leaseExpiry("Tester", defaults: defaults, now: now) != nil)
        #expect(GhostEngineSession.leaseExpiry("Tester", defaults: defaults, now: now.addingTimeInterval(31)) == nil)
    }
}
