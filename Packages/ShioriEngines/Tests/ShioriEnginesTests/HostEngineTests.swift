import Testing
import Foundation
@testable import ShioriEngines

/// The sample ghosts run through ShioriHost as the widget will: boot, random talk, a tap, close.
/// Serialized like EngineTests, so the ghosts' timings don't depend on what else is running.
@Suite(.serialized)
struct HostEngineTests {
    /// Opens a fresh copy of a sample ghost
    func open(_ nar: String, userName: String = "Alex") throws -> ShioriHost {
        var environment = ShioriHost.Environment()
        environment.userName = userName
        return try ShioriHost(directory: try SampleGhosts.master(nar), environment: environment)
    }

    /// The sample ghosts by engine, and what each says somewhere when its head is tapped
    static let ghosts: [(nar: String, kind: ShioriKind)] = [
        ("1st-innerport", .satori), ("sweet_dreams_v1.0.0", .satori),
        ("toxic666", .kawari), ("BTH4th_last", .kawari),
        ("balloons_v1.0.3", .yaya), ("quiet_conversation_over_tea_v1.0.0", .yaya), ("konnoyayame", .yaya),
    ]

    @Test(arguments: ghosts.map(\.nar))
    func everySampleGhostGreetsAndTalks(_ nar: String) throws {
        let host = try open(nar)
        defer { host.close() }
        #expect(host.kind == Self.ghosts.first { $0.nar == nar }?.kind)
        let started = ContinuousClock.now
        let boot = try #require(host.boot())
        #expect(ScriptCommands.showsText(boot))
        // Two talks in a row: random talk works again after the first
        for _ in 0..<2 {
            let talk = try #require(host.randomTalk())
            #expect(ScriptCommands.showsText(talk))
            #expect(!talk.contains("\\![raise"))  // raises are followed, not left for the player
        }
        // Well inside a widget's time: boot and two talks
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func kawariAnswersInJapaneseThroughShiftJIS() throws {
        // BTH4th's head reactions ("痛っ!! やめてよ！", "いったぁ！") come back as Japanese text. It only reacts once
        // booted, which tap() does for it.
        let host = try open("BTH4th_last")
        defer { host.close() }
        let reaction = try #require(host.tap(character: 0, part: "Head"))
        #expect(reaction.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) })
    }

    @Test func toxic666sTalkComesThroughRaise() throws {
        // toxic666's random talk is a \![raise] to the talk itself, and its head tap opens a menu
        let host = try open("toxic666")
        defer { host.close() }
        let menu = try #require(host.tap(character: 0, part: "Head"))
        #expect(menu.contains("\\q["))
    }

    @Test func aya5GhostsRunOnYAYA() throws {
        // quiet_conversation repackaged the AYA5 way: aya5.dll (not a YAYA build) with aya5.txt
        let master = try SampleGhosts.master("quiet_conversation_over_tea_v1.0.0")
        let fm = FileManager.default
        try fm.removeItem(at: master.appendingPathComponent("yaya.dll"))
        try Data("MZ".utf8).write(to: master.appendingPathComponent("aya5.dll"))
        try fm.moveItem(at: master.appendingPathComponent("yaya.txt"), to: master.appendingPathComponent("aya5.txt"))
        try fm.moveItem(at: master.appendingPathComponent("yaya_emerg.txt"), to: master.appendingPathComponent("aya5_emerg.txt"))
        let descript = master.appendingPathComponent("descript.txt")
        try String(contentsOf: descript, encoding: .utf8).replacingOccurrences(of: "shiori,yaya.dll", with: "shiori,aya5.dll")
            .write(to: descript, atomically: true, encoding: .utf8)
        var environment = ShioriHost.Environment()
        environment.userName = "Robin"
        let host = try ShioriHost(directory: master, environment: environment)
        defer { host.close() }
        #expect(host.kind == .yaya)
        #expect(try #require(host.boot()).contains("Robin"))
        #expect(ScriptCommands.showsText(try #require(host.randomTalk())))
    }

    @Test func pluginsBuiltIntoTheAppAnswer() throws {
        // A YAYA ghost asks saori_cpuid and gomi, as Zichqec's templates' system menus do; iOS can't load the DLLs
        let master = try SampleGhosts.master("quiet_conversation_over_tea_v1.0.0")
        try "OnPluginTest\r\n{\r\n\t\"\\0\" + FUNCTIONEX(\"saori/saori_cpuid.dll\",\"os.name\") + \"/\" + FUNCTIONEX(\"gomi.dll\",\"-n\") + \"/\" + FUNCTIONEX(\"missing.dll\",\"x\") + \"\\e\"\r\n}\r\n"
            .write(to: master.appendingPathComponent("plugin_test.dic"), atomically: true, encoding: .utf8)
        let config = master.appendingPathComponent("yaya.txt")
        try (String(contentsOf: config, encoding: .utf8) + "\r\ndic, plugin_test.dic\r\n").write(to: config, atomically: true, encoding: .utf8)
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        let script = try #require(host.script(for: "OnPluginTest"))
        #expect(script.hasPrefix("\\0macOS/0/"))
        #expect(SaoriBuiltins.has("SAORI_CPUID.DLL") && !SaoriBuiltins.has("missing.dll"))
    }

    @Test func satoriGhostsReachThePluginsToo() throws {
        // 1st-innerport registers saori_cpuid.dll in satori_conf.txt (＠SAORI) and asks it about the computer
        let master = try SampleGhosts.master("1st-innerport")
        try #require("＊OnPluginTest\r\n（cpuid,os.name）\r\n".data(using: .shiftJIS))
            .write(to: master.appendingPathComponent("dic_plugin_test.txt"))
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        let script = try #require(host.script(for: "OnPluginTest"))
        #expect(script.contains("macOS"))
    }

    @Test func pluginsKnowWhichGhostCallsThem() throws {
        // A Kawari 8 ghost registers a plugin with saoriregist and calls it: the plugin sees the ghost asking
        SaoriBuiltins.register("whoasks.dll") { arguments in
            ((SaoriBuiltins.callingGhost?.lastPathComponent ?? "nobody") + ":" + arguments.joined(separator: ","), [])
        }
        let master = FileManager.default.temporaryDirectory.appendingPathComponent("kawari-plugin-\(UUID().uuidString)/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        try Data("=kis\nsaoriregist kidney\\whoasks.dll who;\n=end\nSystem.Callback.OnGET : $(callsaori who a b)\n".utf8)
            .write(to: master.appendingPathComponent("kawarirc.kis"))
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        #expect(host.script(for: "OnTest") == "master:a,b")
        #expect(SaoriBuiltins.callingGhost == nil)
    }

    @Test func yayaGhostsGreetTheUserByName() throws {
        // quiet_conversation_over_tea learns the user's name from OnNotifyUserInfo, like a YAYA template on SSP
        let host = try open("quiet_conversation_over_tea_v1.0.0", userName: "Robin")
        defer { host.close() }
        let boot = try #require(host.boot())
        #expect(boot.contains("Robin"))
    }

    @Test func choosingAMenuItemRunsItsEvent() throws {
        // quiet_conversation's menu: double-click, then "Talk" (\q[Talk,OnAiTalk])
        let host = try open("quiet_conversation_over_tea_v1.0.0")
        defer { host.close() }
        let menu = try #require(host.tap(character: 0, part: ""))
        #expect(menu.contains("\\q[Talk,OnAiTalk]"))
        let talk = try #require(host.choose(title: "Talk", id: "OnAiTalk"))
        #expect(ScriptCommands.showsText(talk) && !talk.contains("\\q[Talk,"))
    }

    @Test func satoriChoicesAnswer() throws {
        // Sweet Dreams asks questions with \q[＊Yes,LikeBugs＊Yes1]-style choices (a Satori jump to a talk)
        let host = try open("sweet_dreams_v1.0.0")
        defer { host.close() }
        var question: (title: String, id: String)?
        for _ in 0..<100 where question == nil {
            guard let talk = host.randomTalk() else { break }
            question = ScriptCommands.choices(in: talk).first
        }
        let choice = try #require(question)
        #expect(ScriptCommands.showsText(try #require(host.choose(title: choice.title, id: choice.id))))
    }

    @Test func savedVariablesSurviveClosingAndReopening() throws {
        // The engines write their save files on unload: Satori's username resource comes back after a reload
        let master = try SampleGhosts.master("1st-innerport")
        let first = try ShioriHost(directory: master)
        let name = first.resource("username")
        first.close()
        #expect(name != nil)
        #expect(FileManager.default.fileExists(atPath: master.appendingPathComponent("satori_savedata.txt").path)
            || FileManager.default.fileExists(atPath: master.appendingPathComponent("satori_savedata.sat").path))
        let second = try ShioriHost(directory: master)
        defer { second.close() }
        #expect(second.resource("username") == name)
    }

    @Test func kawari7GhostsAreConvertedWhenLoaded() throws {
        // alto is a Kawari 7 ghost (kawari.ini): the host converts it for Kawari 8 before loading it (Kawari7)
        let host = try open("alto_v110")
        defer { host.close() }
        #expect(host.kind == .kawari)
        #expect(ScriptCommands.showsText(try #require(host.boot())))
    }

    /// A Kawari 8 ghost with these dictionary lines
    func kawariGhost(_ lines: String) throws -> URL {
        let master = try SampleGhosts.emptyFolder()
        try Data(lines.utf8).write(to: master.appendingPathComponent("kawarirc.kis"))
        return master
    }

    /// Scripts that call themselves many times over need more stack than a background thread has (512 KB): they
    /// crashed (SIGBUS)
    @Test func deepScriptsHaveRoom() throws {
        let host = try ShioriHost(directory: try kawariGhost("""
            System.Callback.OnGET : $(setstr n 0)${deep}
            deep : $(inc n; if $[ ${n} < 500 ] $(echo ${deep}) else $(echo "bottom"))
            """), kind: .kawari)
        defer { host.close() }
        #expect(host.resource("OnTest") == "bottom")
    }

    /// A script that never stops calling itself is given up on, not left to crash or hang, and the ghost still answers
    /// afterwards
    @Test(.timeLimit(.minutes(1))) func endlessScriptsAreGivenUpOn() throws {
        let host = try ShioriHost(directory: try kawariGhost("""
            System.Callback.OnGET : ${answer.${System.Request.ID}}
            answer.OnWord : a${answer.OnWord}${answer.OnWord}
            answer.OnScript : $(until 0 $(echo ${answer.OnScript}))
            answer.OnFine : fine
            =kis
            function Again $(Again; Again);
            =end
            answer.OnFunction : $(Again)
            """), kind: .kawari)
        defer { host.close() }
        for id in ["OnWord", "OnScript", "OnFunction"] {
            _ = host.resource(id)
            #expect(host.resource("OnFine") == "fine", "after \(id)")
        }
    }
}
