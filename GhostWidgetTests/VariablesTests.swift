import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// A ghost's own variables: kept from Kawari $(set)/$(inc)/$(if) and Satori ＄/＞ on import, carried out and tested
/// when the widget plays a line
@MainActor
struct VariablesTests {
    func read(_ files: [String: String]) throws -> (dialogues: [GhostConversation], dictionary: [String: [String]], events: [String: [GhostConversation]], touch: [String: [GhostConversation]], choices: [String: [GhostConversation]]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("variables-test-\(UUID().uuidString)")
        let master = root.appendingPathComponent("ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (name, text) in files { try Data(text.utf8).write(to: master.appendingPathComponent(name)) }
        return try GhostImporter().processDialogues(in: root)
    }

    func texts(_ line: GhostConversation) -> [String] { line.orderedTurns.map { "\($0.character):\($0.text)" } }

    // MARK: Kawari

    @Test func kawariSetIncAndDecBecomeMarkers() {
        #expect(GhostImporter.convertVariableCommands("a$(set x 1 ; inc y ; dec z 2)b") == "a[SET:x=1][CALC:y=${y}+1][CALC:z=${z}-2]b")
        #expect(GhostImporter.convertVariableCommands("$(setstr mood \"very happy\")") == "[SET:mood=very happy]")
        // Values worked out by the ghost's own code can't be kept: left to be dropped as before
        #expect(GhostImporter.convertVariableCommands("$(set a ${system.Reference0})") == "$(set a ${system.Reference0})")
        // Local @variables last one script, so there's nothing to remember
        #expect(GhostImporter.convertVariableCommands("$(set @i 0)") == "$(set @i 0)")
    }

    /// Nini-tan's option for her "peeking" reactions (ghost-keeps.txt): one line that flips a switch either way
    static let niniTan = """
    sentence : \\0\\s[0]Settings?\\q[Peeking,Mikire]\\e
    Select.Mikire : \\0\\s[0]$(if ${sw.mikire} $(set sw.mikire 0)"見切れ反応を有効にしますね。"  $(set sw.mikire 1)"見切れ反応を無効化しました。")\\e
    """

    @Test func kawariIfSplitsIntoOneVersionPerBranch() throws {
        let ghost = try read(["dict.txt": Self.niniTan])
        let versions = try #require(ghost.choices["Mikire"])
        #expect(versions.count == 2)
        let on = try #require(versions.first { $0.when == [GhostCondition(lhs: "${sw.mikire}", op: "true")] })
        let off = try #require(versions.first { $0.when == [GhostCondition(lhs: "${sw.mikire}", op: "false")] })
        #expect(texts(on) == ["0:[SURF:surface0][SET:sw.mikire=0]見切れ反応を有効にしますね。"])
        #expect(texts(off) == ["0:[SURF:surface0][SET:sw.mikire=1]見切れ反応を無効化しました。"])
    }

    @Test func kawariConditionsThatCantBeTestedAreDroppedAsBefore() throws {
        let ghost = try read(["dict.txt": """
        sentence : \\0\\s[0]Hi.$(if ${system.OtherGhost} "Friends!" "Alone.")\\e
        sentence : \\0\\s[0]Count: $(if $([ ${n} -ge 3 ]) "lots" "few")\\e
        counter : $(inc n)
        """])
        let hi = ghost.dialogues.filter { $0.charA_text.contains("Hi.") }
        #expect(hi.count == 1 && hi.first?.when == nil && hi.first?.charA_text == "[SURF:surface0]Hi.")
        // n is set somewhere in the ghost, so it can be tested
        let counts = ghost.dialogues.filter { $0.charA_text.contains("Count") }
        #expect(Set(counts.compactMap(\.when)) == [[GhostCondition(lhs: "${n}", op: ">=", rhs: "3")], [GhostCondition(lhs: "${n}", op: "<", rhs: "3")]])
    }

    // MARK: Satori

    /// After 1st-innerport (dic03_Menu.txt): a pat reaction goes on to a scolding while she likes you less than 5, and
    /// answering a question changes how much she likes you
    static let innerport = """
    ＊0Headなでられ
    ：（５）えへへ。
    ＞頭なでられ２	（好感度）＜５

    ＊頭なでられ２
    ：（１０）調子に乗るな。

    ＊
    ：ダイエットした？
    ＿わかった。
    ＿だめ。

    ＊わかった。
    ：（５）はーい！
    ＄好感度＝（好感度）＋２

    ＊だめ。
    ：（２）あ、そう。
    ＄好感度＝（好感度）－１
    ＄気分	むっ
    """

    @Test func satoriJumpsOnAVariableBecomeVersions() throws {
        let ghost = try read(["satori_conf.txt": "", "dic.txt": Self.innerport])
        let pats = try #require(ghost.touch["touch.0.head"])
        let below = GhostCondition(lhs: "${好感度}", op: "<", rhs: "５")
        #expect(pats.count == 2)
        #expect(pats.first { $0.when == [below] }.map(texts) == ["0:[SURF:surface5]えへへ。", "1:[SURF:surface10]調子に乗るな。"])
        // Liking you 5 or more: no jump, the block plays alone
        #expect(pats.first { $0.when == [below.negated] }.map(texts) == ["0:[SURF:surface5]えへへ。"])
    }

    @Test func satoriSettingBecomesMarkers() throws {
        let ghost = try read(["satori_conf.txt": "", "dic.txt": Self.innerport])
        // Where the ＄ line is: after what she says
        #expect(ghost.choices["わかった。"]?.first.map(texts) == ["0:[SURF:surface5]はーい！[CALC:好感度=${好感度}＋２]"])
        #expect(ghost.choices["だめ。"]?.first.map(texts) == ["0:[SURF:surface2]あ、そう。[CALC:好感度=${好感度}－１][SET:気分=むっ]"])
    }

    @Test func satoriConditionsOnSomethingElseCountAsNotHolding() throws {
        let ghost = try read(["satori_conf.txt": "", "dic.txt": """
        ＊
        ：ニュース！
        ＞大量	（Ｒ０）＞１０

        ＊大量
        ：たくさん！
        """])
        // （Ｒ０） is a value from the desktop baseware, which the widget doesn't have
        #expect(ghost.dialogues.map(texts) == [["0:ニュース！"]])
        #expect(ghost.dialogues.first?.when == [] || ghost.dialogues.first?.when == nil)
    }

    // MARK: Playing

    @Test func playingCarriesOutMarkersInSpeakingOrder() {
        var dictionary = GhostDictionary(entries: ["好感度": ["dictionary value"]])
        dictionary.variables = ["好感度": "3"]
        let line = GhostConversation(turns: [GhostTurn(character: 0, text: "[CALC:好感度=${好感度}＋２]Now ${好感度}."),
                                             GhostTurn(character: 1, text: "[SET:mood=happy]${mood}!")],
                                     charA_surface: "surface0", charB_surface: "surface10")
        let played = dictionary.play(line, userName: "", random: false)
        #expect(texts(played) == ["0:Now 5.", "1:happy!"])
        #expect(dictionary.variables == ["好感度": "5", "mood": "happy"])
        // expand shows the line the same way without keeping what it did
        var unchanged = GhostDictionary()
        unchanged.variables = ["好感度": "3"]
        #expect(texts(unchanged.expand(line, userName: "", random: false)) == ["0:Now 5.", "1:happy!"])
        #expect(unchanged.variables == ["好感度": "3"])
    }

    @Test func conditionsPickTheLine() {
        var dictionary = GhostDictionary()
        func line(_ when: [GhostCondition]) -> GhostConversation {
            var l = GhostConversation(charA_text: "x", charA_surface: "surface0", charB_text: "", charB_surface: "surface10")
            l.when = when
            return l
        }
        let likesYou = line([GhostCondition(lhs: "${好感度}", op: ">=", rhs: "５")])
        // Unset counts as 0
        #expect(!dictionary.holds(likesYou))
        dictionary.variables["好感度"] = "7"
        #expect(dictionary.holds(likesYou))
        #expect(dictionary.holds(line([GhostCondition(lhs: "${sw}", op: "false")])))
        dictionary.variables["sw"] = "1"
        #expect(dictionary.holds(line([GhostCondition(lhs: "${sw}", op: "true")])))
        dictionary.variables["更新"] = "通常"
        #expect(dictionary.holds(line([GhostCondition(lhs: "${更新}", op: "==", rhs: "通常")])))
        #expect(!dictionary.holds(line([GhostCondition(lhs: "${更新}", op: "==", rhs: "大量")])))
        // The hour, as Satori's （現在時）
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 12))!
        #expect(dictionary.holds(line([GhostCondition(lhs: "%hour", op: "<", rhs: "１６")]), date: noon))
        #expect(!dictionary.holds(line([GhostCondition(lhs: "%hour", op: "<", rhs: "１０")]), date: noon))
    }

    @Test func arithmetic() {
        #expect(GhostDictionary.calculate("3+4*2") == "11")
        #expect(GhostDictionary.calculate("１０－３") == "7")
        // An unset variable is empty, which counts as 0
        #expect(GhostDictionary.calculate("+1") == "1")
        #expect(GhostDictionary.calculate("-1") == "-1")
        #expect(GhostDictionary.calculate("7/2") == "3.5")
        #expect(GhostDictionary.calculate("7/0") == nil)
        #expect(GhostDictionary.calculate("むっ+1") == nil)
    }

    @Test func oppositeConditions() {
        #expect(GhostCondition(lhs: "a", op: "<", rhs: "5").negated == GhostCondition(lhs: "a", op: ">=", rhs: "5"))
        #expect(GhostCondition(lhs: "a", op: "true").negated.negated == GhostCondition(lhs: "a", op: "true"))
    }

    @Test func variablesAreRemembered() throws {
        // A memory saved before variables existed still loads
        let old = #"{"firstMet": 0, "topics": 4, "touches": {"0": 2}}"#
        let memory = try JSONDecoder().decode(GhostMemory.self, from: Data(old.utf8))
        #expect(memory.topics == 4 && memory.variables.isEmpty)
        var updated = memory
        updated.variables["好感度"] = "5"
        let again = try JSONDecoder().decode(GhostMemory.self, from: JSONEncoder().encode(updated))
        #expect(again.variables == ["好感度": "5"])
    }

    @Test func conditionsSurviveSavingAndTranslating() throws {
        var line = GhostConversation(turns: [GhostTurn(character: 0, text: "[SET:a=1]こんにちは")], charA_surface: "surface0", charB_surface: "surface10")
        line.when = [GhostCondition(lhs: "${a}", op: "true")]
        let saved = try JSONDecoder().decode(GhostConversation.self, from: JSONEncoder().encode(line))
        #expect(saved.when == line.when)
        // The translator works through mapTexts, and leaves markers alone
        #expect(line.mapTexts { $0 }.when == line.when)
        #expect(GhostTranslator.split("[SET:気分=むっ]こんにちは") == ["[SET:気分=むっ]", "こんにちは"])
    }
}
