import Testing
import Foundation
@testable import ShioriEngines

/// A stand-in engine that answers each event ID with a fixed script and records what it was sent
final class ScriptedEngine: ShioriEngine, @unchecked Sendable {
    var scripts: [String: String]
    private(set) var requests: [String] = []
    /// OnTranslate requests (every script goes through one), kept apart so the others read as the events sent
    private(set) var translations: [String] = []
    private(set) var loaded = 0
    private(set) var unloaded = 0

    init(_ scripts: [String: String]) { self.scripts = scripts }

    func load(_ directory: URL) -> Int? { loaded += 1; return 7 }
    func unload(_ instance: Int) { unloaded += 1 }

    func request(_ instance: Int, _ request: Data) -> Data? {
        let text = String(decoding: request, as: UTF8.self)
        let id = text.components(separatedBy: "\r\n").first { $0.hasPrefix("ID: ") }.map { String($0.dropFirst(4)) } ?? ""
        if id == "OnTranslate" { translations.append(text) } else { requests.append(text) }
        guard let script = scripts[id] else { return Data("SHIORI/3.0 204 No Content\r\nCharset: UTF-8\r\n\r\n".utf8) }
        return Data("SHIORI/3.0 200 OK\r\nCharset: UTF-8\r\nValue: \(script)\r\n\r\n".utf8)
    }

    /// The IDs requested, in order, with their method
    var sent: [String] {
        requests.map { r in
            let lines = r.components(separatedBy: "\r\n")
            return "\(lines[0].split(separator: " ")[0]) \(lines.first { $0.hasPrefix("ID: ") }?.dropFirst(4) ?? "")"
        }
    }
}

@Suite struct HostLogicTests {
    func host(_ scripts: [String: String], descript: String = "charset,UTF-8\r\nname,Test\r\nsakura.name,Sakura\r\nkero.name,Unyuu\r\n",
              environment: ShioriHost.Environment = .init()) throws -> (ShioriHost, ScriptedEngine) {
        let dir = try SampleGhosts.emptyFolder()
        try Data(descript.utf8).write(to: dir.appendingPathComponent("descript.txt"))
        let engine = ScriptedEngine(scripts)
        return (try ShioriHost(directory: dir, kind: .satori, engine: engine, environment: environment), engine)
    }

    // MARK: Messages

    @Test func requestsAreSHIORI3WithReferencesAndNoLineBreaksInValues() {
        var request = ShioriRequest(id: "OnMouseDoubleClick", references: ["0", "line\r\nbreak"])
        request.headers = [("Status", "talking")]
        let text = String(decoding: request.encoded(charset: .utf8, sender: "Host"), as: UTF8.self)
        #expect(text == "GET SHIORI/3.0\r\nCharset: UTF-8\r\nSender: Host\r\nSecurityLevel: local\r\nID: OnMouseDoubleClick\r\n"
            + "Status: talking\r\nReference0: 0\r\nReference1: line break\r\n\r\n")
        #expect(ShioriRequest(.notify, id: "basewarename").encoded(charset: .utf8, sender: "H").starts(with: Data("NOTIFY SHIORI/3.0\r\n".utf8)))
    }

    @Test func requestsInShiftJISUseWindowsCodePage() {
        // ① is in CP932 but not in plain Shift_JIS: Kawari ghosts use such characters
        let data = ShioriRequest(id: "日本①").encoded(charset: .shiftJIS, sender: "H")
        #expect(data.range(of: Data([0x93, 0xFA, 0x96, 0x7B, 0x87, 0x40])) != nil)
    }

    @Test func responsesAreReadInTheirOwnCharset() throws {
        var sjis = Data("SHIORI/3.0 200 OK\r\nCharset: Shift_JIS\r\nValue: \\0".utf8)
        sjis.append(contentsOf: [0x93, 0xFA, 0x96, 0x7B])  // 日本
        sjis.append(contentsOf: Data("\\e\r\n\r\n".utf8))
        // Declared Shift_JIS wins over the UTF-8 the request was sent in
        let response = try #require(ShioriResponse(sjis, assuming: .utf8))
        #expect(response.status == 200 && response.value == "\\0日本\\e" && response["Charset"] == "Shift_JIS")
        // No Charset header: the request's charset is assumed
        var bare = Data("SHIORI/3.0 200 OK\r\nValue: ".utf8)
        bare.append(contentsOf: [0x93, 0xFA, 0x96, 0x7B])
        bare.append(contentsOf: Data("\r\n\r\n".utf8))
        #expect(ShioriResponse(bare, assuming: .shiftJIS)?.value == "日本")
        #expect(ShioriResponse(Data("SHIORI/3.0 204 No Content\r\n\r\n".utf8), assuming: .utf8)?.value == nil)
        #expect(ShioriResponse(Data("HTTP/1.1 200 OK\r\n\r\n".utf8), assuming: .utf8) == nil)
    }

    // MARK: SakuraScript

    @Test func commandsAreFoundWithQuotesAndEscapes() {
        let script = #"\0Hi\![raise,OnX,"a,b",c""d]\\![raise,no]\![embed,OnY,x\]y]"#
        let commands = ScriptCommands.commands(in: script)
        #expect(commands.map(\.arguments) == [["raise", "OnX", "a,b", "c\"\"d"], ["embed", "OnY", "x]y"]])
        #expect(String(script[commands[0].range]) == #"\![raise,OnX,"a,b",c""d]"#)
    }

    @Test func percentWordsAreFilledInButNotEscapedOnes() {
        let words = [("selfname", "Sakura"), ("selfname2", "Sakura2"), ("username", "Alex")]
        #expect(ScriptCommands.expandWords(in: #"%selfname2, %selfname: hi %username! 100\%username"#, words)
            == #"Sakura2, Sakura: hi Alex! 100\%username"#)
        #expect(ScriptCommands.expandWords(in: "50% off %unknown", words) == "50% off %unknown")
    }

    @Test func surfaceOnlyScriptsShowNothing() {
        #expect(!ScriptCommands.showsText(#"\1\s[-1]\0\s[100]"#))
        #expect(!ScriptCommands.showsText(#"\0\s0\w9\_w[300]\![set,alpha,5]\n[half]\e"#))
        #expect(ScriptCommands.showsText(#"\0\s[5]Hello\e"#))
        #expect(ScriptCommands.showsText(#"\0　む～\e"#))
        #expect(ScriptCommands.showsText(#"\0\q[Yes,OnYes]\e"#))
        #expect(ScriptCommands.showsText(#"\0\\\e"#))  // an escaped backslash is text
    }

    // MARK: Host

    @Test func loadingSendsHostInformationAndClosingUnloads() throws {
        var environment = ShioriHost.Environment()
        environment.userName = "Alex"
        environment.userBirthday = DateComponents(year: 1990, month: 4, day: 2)
        let (host, engine) = try host([:], environment: environment)
        #expect((host.ghostName, host.sakuraName, host.keroName) == ("Test", "Sakura", "Unyuu"))
        #expect(engine.sent == ["NOTIFY basewarename", "NOTIFY basewareversion", "NOTIFY ownerghostname",
                                "NOTIFY installedghostname", "NOTIFY OnNotifySelfInfo", "NOTIFY OnNotifyUserInfo"])
        #expect(engine.requests.last?.contains("Reference0: Alex\r\nReference1: Alex\r\nReference2: 1990,4,2\r\n") == true)
        host.close()
        host.close()
        #expect(engine.loaded == 1 && engine.unloaded == 1)
        #expect(host.script(for: "OnBoot") == nil)  // closed: nothing more is sent
    }

    @Test func aBirthdayWithoutItsYearIsntSent() throws {
        var environment = ShioriHost.Environment()
        environment.userBirthday = DateComponents(month: 10, day: 13)
        let (host, engine) = try host([:], environment: environment)
        #expect(engine.requests.last?.contains("Reference2: \r\n") == true)
        host.close()
    }

    @Test func eventsBootTheGhostFirstAndClosingSaysGoodbye() throws {
        let (host, engine) = try host(["OnMouseDoubleClick": "ouch"])
        #expect(host.tap(character: 0, part: "Head") == "ouch")
        #expect(host.tap(character: 0, part: "Head") == "ouch")
        host.close()
        #expect(Array(engine.sent.dropFirst(6)) == ["GET OnBoot", "GET OnMouseDoubleClick", "GET OnMouseDoubleClick", "GET OnClose"])
    }

    @Test func theTimeSignalIsOnHourTimeSignal() throws {
        let (host, engine) = try host(["OnHourTimeSignal": "It's noon"])
        #expect(host.timeSignal() == "It's noon")
        #expect(Array(engine.sent.suffix(2)) == ["GET OnBoot", "GET OnHourTimeSignal"])
    }

    @Test func raisedEventsInterruptTheRestOfTheScript() throws {
        let (host, _) = try host([
            "OnBoot": #"\0Hi\![raise,OnNext,a]never shown"#,
            "OnNext": #"\1Next"#,
            "OnQuiet": #"\0A\![raise,OnSilent]B\e"#,
        ])
        #expect(host.script(for: "OnBoot") == #"\0Hi\1Next"#)
        // A raised event with nothing to say leaves the script as it was, minus the command
        #expect(host.script(for: "OnQuiet") == #"\0AB\e"#)
    }

    @Test func embedsAreReplacedAndNotifiesSent() throws {
        let (host, engine) = try host([
            "OnTalk": #"\0It is \![embed,OnWeather,today] here.\![notify,OnSaw,1]\e"#,
            "OnWeather": "sunny",
        ])
        #expect(host.script(for: "OnTalk") == #"\0It is sunny here.\e"#)
        #expect(engine.sent.suffix(3) == ["GET OnTalk", "GET OnWeather", "NOTIFY OnSaw"])
        #expect(engine.requests.first { $0.contains("ID: OnWeather") }?.contains("Reference0: today") == true)
    }

    @Test func aGhostRaisingItselfStops() throws {
        let (host, engine) = try host(["OnLoop": #"\0x\![raise,OnLoop]"#])
        let script = try #require(host.script(for: "OnLoop"))
        #expect(script.hasPrefix(#"\0x\0x"#))
        #expect(engine.sent.filter { $0 == "GET OnLoop" }.count <= host.maxRaiseDepth + 1)
    }

    @Test func wordsAreFilledFromTheGhostAndTheHost() throws {
        var environment = ShioriHost.Environment()
        environment.userName = "Alex"
        environment.now = { Date(timeIntervalSince1970: 0) }
        let (host, _) = try host(["OnBoot": #"\0Hi %username, I'm %selfname and %keroname."#], environment: environment)
        #expect(host.script(for: "OnBoot") == #"\0Hi Alex, I'm Sakura and Unyuu."#)
        // A ghost that keeps the user's name answers the username resource, which wins
        let (named, _) = try self.host(["OnBoot": "%username", "username": "Master"])
        #expect(named.script(for: "OnBoot") == "Master")
    }

    @Test func choicesGoToTheirEventOrToOnChoiceSelect() throws {
        let (host, engine) = try host(["OnMenuExec": "menu", "OnChoiceSelect": "chose"])
        #expect(host.choose(title: "Menu", id: "OnMenuExec", arguments: ["1"]) == "menu")
        #expect(host.choose(title: "Yes", id: "yes") == "chose")
        #expect(engine.sent.suffix(3) == ["GET OnMenuExec", "GET OnChoiceSelectEx", "GET OnChoiceSelect"])
        #expect(engine.requests.last?.contains("Reference0: yes") == true)
    }

    @Test func randomTalkTicksPastSurfaceChanges() throws {
        let (host, engine) = try host(["OnSecondChange": #"\0\s[100]"#, "OnMinuteChange": #"\0Talk!"#])
        #expect(host.randomTalk() == #"\0Talk!"#)
        #expect(engine.sent.filter { $0 == "GET OnSecondChange" }.count == 60)
        #expect(engine.requests.last?.contains("Reference3: 1\r\nReference4: 60\r\n") == true)
    }

    @Test func aGhostInUseByAnotherHostIsBusy() throws {
        let (first, _) = try host([:])
        var environment = ShioriHost.Environment()
        environment.lockTimeout = .milliseconds(100)
        #expect(throws: ShioriHost.Failure.busy) {
            try ShioriHost(directory: first.directory, kind: .satori, engine: ScriptedEngine([:]), environment: environment)
        }
        first.close()
        #expect(throws: Never.self) {
            try ShioriHost(directory: first.directory, kind: .satori, engine: ScriptedEngine([:]), environment: environment)
        }
    }

    // MARK: Detection

    @Test func theEngineIsDetectedFromDescriptOrItsFiles() throws {
        func folder(_ files: [String: String]) throws -> URL {
            let dir = try SampleGhosts.emptyFolder()
            for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
            return dir
        }
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "name,A\r\nshiori,satori.dll\r\n"])) == .satori)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "SHIORI, yaya.dll"])) == .yaya)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,shiori.dll", "kawarirc.kis": ""])) == .kawari)
        #expect(ShioriKind.detect(in: try folder(["kawari.ini": ""])) == .kawari)
        #expect(ShioriKind.detect(in: try folder(["satori_conf.txt": ""])) == .satori)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,aya.dll", "aya.txt": ""])) == nil)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,misaka.dll"])) == nil)
        // AYA5-era ghosts and renamed YAYAs: the dll's own config, if it lists YAYA dictionaries
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,aya5.dll", "aya5.txt": "dic, a.dic"])) == .yaya)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,shiori.dll", "shiori.txt": "dicdir, dic"])) == .yaya)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,shiori.dll", "shiori.txt": "name, x"])) == nil)
        #expect(ShioriKind.detect(in: try folder(["descript.txt": "shiori,aya.dll", "aya.txt": "dic, a.dic"])) == nil)
    }

    @Test func yayaReadsRequestsInItsConfiguredCharset() throws {
        let dir = try SampleGhosts.emptyFolder()
        try Data("charset, Shift_JIS\r\ncharset.output, UTF-8 // the protocol\r\n".utf8).write(to: dir.appendingPathComponent("yaya.txt"))
        #expect(ShioriKind.yaya.defaultCharset(in: dir) == .utf8)
        try Data("charset,Shift_JIS\r\n".utf8).write(to: dir.appendingPathComponent("yaya.txt"))
        #expect(ShioriKind.yaya.defaultCharset(in: dir) == .shiftJIS)
        #expect(ShioriKind.kawari.defaultCharset(in: dir) == .shiftJIS)
        // An AYA5-era ghost's config is named after its dll
        let aya5 = try SampleGhosts.emptyFolder()
        try Data().write(to: aya5.appendingPathComponent("aya5.dll"))
        try Data("charset, Shift_JIS\r\n".utf8).write(to: aya5.appendingPathComponent("aya5.txt"))
        #expect(ShioriKind.yaya.defaultCharset(in: aya5) == .shiftJIS)
    }

    @Test func anchorsGoToTheirEventOrToOnAnchorSelect() throws {
        let (host, engine) = try host(["OnNews": "\\0News.", "OnAnchorSelect": "\\0Plain.", "OnAnchorSelectEx": "\\0Ex."])
        #expect(host.anchor(text: "the news", id: "OnNews") == "\\0News.")
        #expect(host.anchor(text: "a memo", id: "Memo", arguments: ["7"]) == "\\0Ex.")
        #expect(engine.requests.last?.contains("ID: OnAnchorSelectEx\r\nReference0: a memo\r\nReference1: Memo\r\nReference2: 7\r\n") == true)
        engine.scripts["OnAnchorSelectEx"] = nil
        #expect(host.anchor(text: "a memo", id: "Memo") == "\\0Plain.")
    }

    // MARK: Running live (the stage)

    @Test func secondsTickWithCanTalkAndMinutes() throws {
        let (host, engine) = try host(["OnMinuteChange": "\\0A minute.", "OnBoot": "\\0Hi."])
        for _ in 0..<59 { #expect(host.secondChange(canTalk: true, idleSeconds: 5) == nil) }
        #expect(engine.requests.last?.contains("ID: OnSecondChange\r\n") == true)
        #expect(engine.requests.last?.contains("Reference3: 1\r\nReference4: 5\r\n") == true)
        // The 60th second is also a minute
        #expect(host.secondChange(canTalk: false, idleSeconds: 0) == "\\0A minute.")
    }

    @Test func scriptsGoThroughOnTranslate() throws {
        let (host, engine) = try host(["OnBoot": "\\0Hi.", "OnTranslate": "\\0Hello there."])
        #expect(host.boot() == "\\0Hello there.")
        #expect(engine.translations.last?.contains("ID: OnTranslate\r\nReference0: \\0Hi.\r\n") == true)
        // Not handled: the script as it was
        engine.scripts["OnTranslate"] = nil
        #expect(host.boot() == "\\0Hi.")
    }

    @Test func propertiesAreFilledIn() throws {
        var environment = ShioriHost.Environment()
        environment.basewareVersion = "2.1"
        let (host, _) = try host(["OnBoot": "\\0%property[baseware.name] %property[baseware.version], %property[currentghost.sakuraname]%property[nothing.here].\\e"],
                                 environment: environment)
        #expect(host.boot() == "\\0UkagakaWidget 2.1, Sakura.\\e")
    }

    @Test func theLastEventThatSpokeIsKept() throws {
        let (host, _) = try host(["OnMouseClick": "\\0Ouch.", "OnSecondChange": "\\e"])
        #expect(host.lastSpoken == nil)
        _ = host.tap(character: 0, part: "Head")
        #expect(host.lastSpoken?.id == "OnMouseClick" && host.lastSpoken?.references[4] == "Head")
        // A script that shows nothing doesn't count
        _ = host.secondChange(canTalk: true, idleSeconds: 0)
        #expect(host.lastSpoken?.id == "OnMouseClick")
    }

    @Test func rightClicksAndTalkingToTheGhost() throws {
        let (host, engine) = try host(["OnMouseClick": "\\0Menu?", "OnCommunicate": "\\0You said so."])
        #expect(host.click(character: 0, part: "Head", button: 1) == "\\0Menu?")
        #expect(engine.requests.last?.contains("Reference3: 0\r\nReference4: Head\r\nReference5: 1\r\n") == true)
        #expect(host.communicate("hello") == "\\0You said so.")
        #expect(engine.requests.last?.contains("ID: OnCommunicate\r\nReference0: user\r\nReference1: hello\r\n") == true)
    }

    @Test func strokesInputsAndTheGoodbye() throws {
        var environment = ShioriHost.Environment()
        environment.answersInputBoxes = false
        let (host, engine) = try host([
            "OnBoot": "\\0Your name?\\![open,inputbox,OnNameTeach,-1]\\e", "OnMouseMove": "\\0Purr.",
            "OnNameTeach": "\\0Hello.", "OnUserInput": "\\0Noted.", "OnUserInputCancel": "\\0Fine.", "OnClose": "\\0Bye.",
        ], environment: environment)
        // The box stays in the script for the stage to show
        #expect(host.boot()?.contains("\\![open,inputbox,OnNameTeach,-1]") == true)
        #expect(host.stroke(character: 0, part: "Head") == "\\0Purr.")
        #expect(engine.requests.last?.contains("ID: OnMouseMove\r\n") == true)
        #expect(host.answerInput(id: "OnNameTeach", text: "Robin") == "\\0Hello.")
        #expect(engine.requests.last?.contains("Reference0: Robin\r\n") == true)
        #expect(host.answerInput(id: "note", text: "x") == "\\0Noted.")
        #expect(host.cancelInput(id: "note") == "\\0Fine.")
        // The goodbye is shown once: closing after it doesn't send OnClose again
        #expect(host.goodbye() == "\\0Bye.")
        host.close()
        #expect(engine.sent.filter { $0 == "GET OnClose" }.count == 1)
    }

    // MARK: Input boxes

    @Test func aBoxAskingTheUsersNameIsAnsweredWithIt() throws {
        var environment = ShioriHost.Environment()
        environment.userName = "Robin"
        let (host, engine) = try host([
            "OnBoot": "\\0What should I call you?\\![open,inputbox,OnNameTeach,-1]\\e",
            "OnNameTeach": "\\0Nice to meet you.\\e",
            "OnUserInput": "\\0Got it.\\e",
            "OnRename": "\\0Again?\\![open,inputbox,username,0,Robin]",
        ], environment: environment)
        // Played on after the question (its \e dropped), the name in Reference0
        #expect(host.boot() == "\\0What should I call you?\\0Nice to meet you.\\e")
        #expect(engine.requests.last?.contains("ID: OnNameTeach\r\nReference0: Robin\r\n") == true)
        // An id that isn't an event goes to OnUserInput, with the id first
        #expect(host.script(for: "OnRename") == "\\0Again?\\0Got it.\\e")
        #expect(engine.requests.last?.contains("ID: OnUserInput\r\nReference0: username\r\nReference1: Robin\r\n") == true)
    }

    @Test func theWidgetLeavesOtherBoxesOpen() throws {
        var environment = ShioriHost.Environment()
        environment.leavesInputBoxesOpen = true
        let (host, engine) = try host(["OnBoot": "\\0What's your favourite food?\\![open,inputbox,OnFood,0,--text=cake]\\e",
                                       "OnFood": "\\0Yum, \\![raise,OnEcho,x]\\e", "OnUserInputCancel": "\\0Never mind."],
                                      environment: environment)
        let asked = host.boot()
        #expect(asked?.contains("favourite food") == true)
        #expect(host.openBoxes == [ShioriHost.InputBox(kind: "inputbox", id: "OnFood", text: "cake")])
        #expect(!engine.requests.contains { $0.contains("OnUserInputCancel") })
        #expect(host.answerInput(id: "OnFood", text: "pie")?.hasPrefix("\\0Yum") == true)
        #expect(host.openBoxes.isEmpty)
    }

    @Test func otherBoxesAreClosed() throws {
        var environment = ShioriHost.Environment()
        environment.userNameKnown = false
        let (host, engine) = try host([
            "OnTask": "\\0Name the task.\\![open,inputbox,OnAddTaskName,-1]\\e",
            "OnName": "\\0Your name?\\![open,inputbox,OnNameTeach,-1]",
            "OnUserInputCancel": "\\0Never mind.",
        ], environment: environment)
        // A task's name isn't the user's: closed, as if dismissed
        #expect(host.script(for: "OnTask") == "\\0Name the task.\\0Never mind.")
        #expect(engine.requests.last?.contains("ID: OnUserInputCancel\r\nReference0: OnAddTaskName\r\nReference1: close\r\n") == true)
        // Nor is a name box answered when the user hasn't given their name
        #expect(host.script(for: "OnName") == "\\0Your name?\\0Never mind.")
        #expect(!engine.sent.contains("GET OnNameTeach"))
    }

    @Test func aBoxOpenedAgainIsClosed() throws {
        // "No, *your* name": the second box in the same script is closed, so the ghost can't keep asking
        let (host, engine) = try host([
            "OnBoot": "\\0Your name?\\![open,inputbox,OnNameTeach,-1]",
            "OnNameTeach": "\\0No, your name.\\![open,inputbox,OnNameTeach,-1]",
            "OnUserInputCancel": "\\0Fine.",
        ])
        #expect(host.boot() == "\\0Your name?\\0No, your name.\\0Fine.")
        #expect(engine.sent.filter { $0 == "GET OnNameTeach" }.count == 1)
    }
}
