import Testing
import Foundation
@testable import ShioriEngines

/// Kawari 7 ghosts converted to run on Kawari 8 (Kawari7.swift): the rewriting rules, and the real Kawari 7 ghosts
/// (Nini-tan and Mayura, bundled with the app; alto and Yohko from reference_files/) running through the host
@Suite(.serialized)
struct Kawari7Tests {
    func converted(_ line: String) -> String {
        var count = 0
        return Kawari7.convertDictionary(line, rewrites: &count)
    }

    // MARK: Rules

    @Test func testsAndExprBecomeExpressions() {
        // Numbers: an empty value is 0, as in Kawari 7
        #expect(converted(#"a : $(if $([ ${freeze} -eq 0 ]) yes no)"#)
            == #"a : $(if $[ $(K7Num ${freeze}) == 0 ] yes else no)"#)
        // Strings are quoted
        #expect(converted(#"a : $(if $([ ${mode} == normal ]) yes)"#) == #"a : $(if $[ ${mode} == "normal" ] yes)"#)
        // expr's grouping: a bare ( and a quoted ")"; its string functions became commands
        #expect(converted(#"a : $(set n $(expr ( ${x} - ${y} ")" / 60))"#)
            == #"a : $(set n $[ ( $(K7Num ${x}) - $(K7Num ${y}) ) / 60 ])"#)
        #expect(converted(#"a : $(expr substr ${s} 3 $(expr length ${s}))"#) == #"a : $[ $(substr ${s} 3 $[ $(length ${s}) ]) ]"#)
        // Among other statements, an expression is echoed
        #expect(converted(#"a : $(set x 1 ; expr ${b} | ${c})"#) == #"a : $(set x 1; echo $[ ${b} || ${c} ])"#)
    }

    @Test func commandsKawari8DroppedGoToStandIns() {
        #expect(converted(#"a : $(? one two three)"#) == #"a : $(K7Choice one two three)"#)
        #expect(converted(#"a : $(split temp ${x} ",")"#) == #"a : $(K7Split temp ${x} ",")"#)
        #expect(converted(#"a : $(get list 2)$(NULL)"#) == #"a : $(get list[2])$(echo "")"#)
    }

    @Test func namesAndLinesKawari8CantReadAreFixed() {
        // - isn't allowed in Kawari 8 names: renamed wherever the name is used
        #expect(converted(#"n-magazine,comic : ${npp-x}$(set flag-a 1)"#) == #"n_magazine,comic : ${npp_x}$(set flag_a 1)"#)
        // ${a&b}: a word in both
        #expect(converted(#"a : ${npp-x&prefecture}"#) == #"a : ${npp_x&prefecture}"#)
        #expect(converted(#"a : ${system-Reference0}"#) == #"a : ${system.Reference0}"#)
        // Match entries and stray text become comments; a lone quote in text is made a character
        #expect(converted(#"["hello"] : \0Hi"#).hasPrefix("# (Kawari 7 match entry)"))
        #expect(converted("会議/ミーティング").hasPrefix("# (Kawari 7)"))
        #expect(converted(#"a : 「${x}"」"#) == #"a : 「${x}”」"#)
    }

    @Test func textKawari8ReadsAsScriptIsQuoted() {
        // Brackets and apostrophes in text were characters in Kawari 7, and $[ wasn't a script
        #expect(converted("a : キャプテン シルバー(") == #"a : キャプテン シルバー"(""#)
        #expect(converted("a : 厨房デスヨ(ﾟдﾟ)！") == #"a : 厨房デスヨ"(ﾟ"дﾟ")"！"#)
        #expect(converted("a : Don't 勇者$[npw]は") == #"a : Don"'"t 勇者"$[npw]"は"#)
        #expect(converted(#"a : $[a\b"c"]"#) == #"a : "$[a\\b\"c\"]""#)
        // A string with escaped quotes in it is left as it is
        #expect(converted(#"a : "\ \\\"\!\'""#) == #"a : "\ \\\"\!\'""#)
        // Only the last of an odd number of quotes is made a character
        #expect(converted(#"a : $(set s "stop") x"y"#) == #"a : $(set s "stop") x”y"#)
        // Control characters go
        #expect(converted("a : x\u{11}y") == "a : xy")
    }

    @Test func scriptsLeftOpenAreClosedAndExprFunctionsConverted() {
        #expect(converted(#"a : $(inc n ; if $([ ${n} -eq 1 ]) $(set n 0)"#) == #"a : $(inc n; if $[ $(K7Num ${n}) == 1 ] $(set n 0))"#)
        #expect(converted("a : 「${x}」と「${\r") == "a : 「${x}」と「\r")
        #expect(converted(#"a : $(set t $(expr index ${s} " 　"))"#) == #"a : $(set t $[ $(K7Index ${s} " 　") ])"#)
        #expect(converted(#"a : $(set t $(expr findpos ${s} " - "))"#) == #"a : $(set t $[ $(match ${s} " - ") + 1 ])"#)
        // Text joined to a substitution is quoted (# would start a comment)
        #expect(converted(##"a : $(if $([ ${list}# == "#" ]) y n)"##) == ##"a : $(if $[ ${list}"#" == "#" ] y else n)"##)
    }

    @Test func convertingTwiceChangesNothing() {
        let line = #"a : $(if $([ ${freeze} -eq 0 ]) $(? x y) no)"#
        #expect(converted(converted(line)) == converted(line))
    }

    // MARK: Real ghosts

    static let ghosts = ["ninitan_ghost", "mayura_ghost", "alto_v110", "yohko030515"]

    /// Every line of the converted dictionaries loads in Kawari 8: its error log (turned on for the test) stays empty
    @Test(arguments: ghosts)
    func everyLineLoads(_ nar: String) throws {
        let master = try SampleGhosts.master(nar)
        _ = try Kawari7.convert(master)
        let log = master.appendingPathComponent("errors.log")
        let rc = master.appendingPathComponent("kawarirc.kis")
        let text = try #require(String(data: try Data(contentsOf: rc), encoding: .shiftJIS))
        try #require(("=kis\nlogfile \"\(log.path)\";\nloglevel error;\n=end\n" + text).data(using: .shiftJIS)).write(to: rc)
        try ShioriHost(directory: master).close()
        let errors = (try? Data(contentsOf: log)).flatMap { String(data: $0, encoding: .shiftJIS) } ?? ""
        #expect(errors.isEmpty, "\(errors)")
    }

    /// A ghost converted by an older version is converted again from its originals
    @Test func olderConversionsAreRedone() throws {
        let master = try SampleGhosts.master("alto_v110")
        _ = try Kawari7.convert(master)
        #expect(!Kawari7.needsConversion(master))
        let rc = master.appendingPathComponent("kawarirc.kis")
        let text = try #require(Kawari7.read(rc))
        try Kawari7.write(text.replacingOccurrences(of: "\(Kawari7.marker)\(Kawari7.version)", with: ""), to: rc)
        #expect(Kawari7.needsConversion(master))
        let dict = master.appendingPathComponent("word_dict.txt")
        let first = try #require(Kawari7.read(dict))
        _ = try Kawari7.convert(master)
        #expect(!Kawari7.needsConversion(master))
        #expect(Kawari7.read(dict) == first)
        // A file the ghost wrote since is kept as it is, not converted again
        try Kawari7.write(text.replacingOccurrences(of: "\(Kawari7.marker)\(Kawari7.version)", with: ""), to: rc)
        let saved = "Saved.memory : \"(kept)\"\n"
        try Kawari7.write(saved, to: dict)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(300)], ofItemAtPath: dict.path)
        _ = try Kawari7.convert(master)
        #expect(Kawari7.read(dict) == saved)
    }

    /// expr index, through its stand-in
    @Test func indexFindsTheFirstOfTheCharacters() throws {
        let master = FileManager.default.temporaryDirectory.appendingPathComponent("k7index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        try Data("dict : d.txt\r\n".utf8).write(to: master.appendingPathComponent("kawari.ini"))
        try Data(#"sentence : \0[$(expr index "ab cd" "dc ")][$(expr index abc x)]\e"#.utf8).write(to: master.appendingPathComponent("d.txt"))
        _ = try Kawari7.convert(master)
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        #expect(host.randomTalk() == #"\0[3][0]\e"#)
    }

    /// ${a&b}: a word in both lists, compared without running them (Yohko's food words use their own list), for words the
    /// ghost adds as it goes too; and the stand-in older conversions wrote
    @Test func wordsInBothListsArePicked() throws {
        let master = try SampleGhosts.emptyFolder()
        try Data("dict : d.txt\r\n".utf8).write(to: master.appendingPathComponent("kawari.ini"))
        try Data(#"""
            food : rice
            food,sweet : ${food&fruit}tart
            food,fruit : apple
            event.OnAnd : ${food&fruit}
            event.OnSelf : ${food&sweet}
            event.OnNone : [${food&nothing}]
            event.OnAdded : $(clear pool ; adddict pool 4 ; adddict pool 5 ; set one 5)${pool&one}
            event.OnOld : $(K7And food fruit)$(K7And food sweet food)
            """#.utf8).write(to: master.appendingPathComponent("d.txt"))
        _ = try Kawari7.convert(master)
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        for (id, answer) in ["OnAnd": "apple", "OnSelf": "appletart", "OnNone": "[]", "OnAdded": "5", "OnOld": "appleappletart"] {
            #expect(host.resource(id) == answer, "\(id)")
        }
    }

    @Test(arguments: ghosts)
    func kawari7GhostsGreetTalkAndReact(_ nar: String) throws {
        let master = try SampleGhosts.master(nar)
        #expect(Kawari7.needsConversion(master))
        let report = try Kawari7.convert(master)
        #expect(!report.files.isEmpty)
        #expect(!Kawari7.needsConversion(master))
        let host = try ShioriHost(directory: master)
        defer { host.close() }
        #expect(host.kind == .kawari)
        let boot = try #require(host.boot())
        // Nini-tan greets by the hour, and between 5 and 7 she looks for TalkBootupEarlymorning while her dictionary
        // spells it TalkBootupEarlymornig: then she boots without a word (on a desktop too)
        let hour = Calendar.current.component(.hour, from: Date())
        if !(nar == "ninitan_ghost" && (5..<7).contains(hour)) { #expect(ScriptCommands.showsText(boot)) }
        let talk = try #require(host.randomTalk())
        #expect(ScriptCommands.showsText(talk))
        // A double-click anywhere on the main character: a reaction or a menu
        #expect(ScriptCommands.showsText(try #require(host.tap(character: 0, part: ""))))
    }
}
