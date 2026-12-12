import Testing
import Foundation
import CoreGraphics
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import Ukagaka_Ghost_Widget

/// The stage's SERIKO player, stepped by hand (Stage_Plan.md phase B)
struct SerikoPlayerTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)
    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func p(_ i: Int, _ method: String, _ surface: Int, _ wait: Int, x: Double = 0, y: Double = 0, targets: [Int] = []) -> SerikoPattern {
        SerikoPattern(index: i, method: method, surface: surface, waitMin: wait, waitMax: wait, x: x, y: y, targets: targets)
    }

    func shell(_ animations: [SerikoAnimation], surface: Int = 0) -> SerikoShell {
        SerikoShell(surfaces: [String(surface): animations])
    }

    var blink: SerikoAnimation {
        SerikoAnimation(id: 1, intervals: ["sometimes"], argument: nil,
                        patterns: [p(0, "overlay", 1002, 0), p(1, "overlay", 1001, 100, x: 5), p(2, "overlay", -1, 50)])
    }

    @Test func aBlinkPlaysItsFramesAndClears() {
        let player = SerikoPlayer(shell: shell([blink]), surface: 0, now: t0, random: { 0 })
        player.advance(to: at(0.5))
        #expect(player.layers == [.init(surface: 0, x: 0, y: 0, method: "base")])
        // The chance is rolled at the first whole second: with 0 it starts, and its first frame waits 0
        player.advance(to: at(1.0))
        #expect(player.layers.last?.surface == 1002)
        player.advance(to: at(1.1))
        #expect(player.layers.last == .init(surface: 1001, x: 5, y: 0, method: "overlay"))
        player.advance(to: at(1.16))
        #expect(player.layers.count == 1)
        #expect(!player.isRunning(1))
    }

    @Test func chancesFollowTheInterval() {
        let rare = SerikoAnimation(id: 2, intervals: ["rarely"], argument: nil, patterns: [p(0, "overlay", 7, 0)])
        let random4 = SerikoAnimation(id: 3, intervals: ["random"], argument: 4, patterns: [p(0, "overlay", 8, 0)])
        // 0.3: under 1/2 (sometimes) but not under 1/4 (rarely, random,4)
        let player = SerikoPlayer(shell: shell([blink, rare, random4]), surface: 0, now: t0, random: { 0.3 })
        player.advance(to: at(1.0))
        #expect(player.layers.map(\.surface) == [0, 1002])
    }

    @Test func runonceStaysOnItsLastFrameAndAlwaysLoops() {
        let once = SerikoAnimation(id: 1, intervals: ["runonce"], argument: nil, patterns: [p(0, "overlay", 50, 0), p(1, "overlay", 51, 200)])
        let bob = SerikoAnimation(id: 2, intervals: ["always"], argument: nil, patterns: [p(0, "move", 0, 100, y: -2), p(1, "move", 0, 100, y: 0)])
        let player = SerikoPlayer(shell: shell([once, bob]), surface: 0, now: t0, random: { 0.9 })
        player.advance(to: at(0.0))
        #expect(player.layers.map(\.surface) == [0, 50])
        player.advance(to: at(0.15))
        #expect(player.offset.y == -2)
        player.advance(to: at(0.25))
        #expect(player.layers.map(\.surface) == [0, 51] && player.offset.y == 0)
        // Long after: the one-off keeps its last frame; the loop is still going
        player.advance(to: at(10.15))
        #expect(player.layers.map(\.surface) == [0, 51])
        #expect(player.isRunning(2) && !player.isRunning(1))
    }

    @Test func talkingStartsTheMouthEveryFewCharacters() {
        let talk = SerikoAnimation(id: 1, intervals: ["talk"], argument: 3, patterns: [p(0, "alternativestart", -1, 0, targets: [2, 3])])
        let mouthA = SerikoAnimation(id: 2, intervals: ["never"], argument: nil, patterns: [p(0, "overlay", 1010, 0), p(1, "overlay", -1, 200)])
        let mouthB = SerikoAnimation(id: 3, intervals: ["never"], argument: nil, patterns: [p(0, "overlay", 1020, 0), p(1, "overlay", -1, 200)])
        let player = SerikoPlayer(shell: shell([talk, mouthA, mouthB]), surface: 0, now: t0, random: { 0.9 })
        player.talk(characters: 2, now: at(0.1))
        player.advance(to: at(0.1))
        #expect(player.layers.count == 1)
        player.talk(characters: 1, now: at(0.2))
        player.advance(to: at(0.2))
        // 0.9 picks the second of (2, 3)
        #expect(player.layers.map(\.surface) == [0, 1020])
        player.advance(to: at(0.45))
        #expect(player.layers.count == 1)
    }

    @Test func baseFramesStopsAndAChangeOfSurface() {
        let swap = SerikoAnimation(id: 1, intervals: ["never"], argument: nil, patterns: [p(0, "base", 5, 0), p(1, "overlay", 60, 0)])
        let other = SerikoAnimation(id: 2, intervals: ["runonce"], argument: nil, patterns: [p(0, "overlay", 61, 0), p(1, "overlay", -2, 1000)])
        let player = SerikoPlayer(shell: shell([swap, other]), surface: 0, now: t0, random: { 0.9 })
        player.start(1, now: at(0))
        player.advance(to: at(0))
        #expect(player.layers.map(\.surface) == [5, 60, 61])
        player.stop(1)
        #expect(player.layers.map(\.surface) == [0, 61])
        // -2 stops everything
        player.advance(to: at(1))
        #expect(player.layers.map(\.surface) == [0] && !player.isRunning(2))
        // A new surface starts over with its own animations (none here)
        player.start(1, now: at(1))
        player.setSurface(3, now: at(1))
        #expect(player.layers.map(\.surface) == [3])
    }

    @Test func backgroundAnimationsAreDrawnBehind() {
        let hair = SerikoAnimation(id: 254, intervals: ["runonce"], argument: nil, patterns: [p(0, "overlay", 8009, 0)], options: ["background"])
        let dress = SerikoAnimation(id: 399, intervals: ["runonce"], argument: nil, patterns: [p(0, "overlay", 6000, 0)])
        let player = SerikoPlayer(shell: shell([hair, dress]), surface: 0, now: t0, random: { 0.9 })
        player.advance(to: t0)
        #expect(player.layers.map(\.surface) == [8009, 0, 6000])
        #expect(GhostImporter.animationStills(shell([hair, dress]))[0]?.map(\.surface) == [6000])
        #expect(GhostImporter.animationStills(shell([hair, dress]), background: true)[0]?.map(\.surface) == [8009])
    }

    @Test func baseFramesThatShowOnTheirOwnSwapTheWidgetsPicture() {
        // always: the first frame; runonce: where it comes to rest; triggered ones don't count
        let always = SerikoAnimation(id: 1, intervals: ["always"], argument: nil, patterns: [p(0, "base", 40, 100), p(1, "base", 41, 100)])
        let runonce = SerikoAnimation(id: 1, intervals: ["runonce"], argument: nil, patterns: [p(0, "base", 50, 100), p(1, "overlay", 7, 100), p(2, "base", 51, 100)])
        let blink = SerikoAnimation(id: 1, intervals: ["sometimes"], argument: nil, patterns: [p(0, "base", 60, 100)])
        let overlayFirst = SerikoAnimation(id: 1, intervals: ["always"], argument: nil, patterns: [p(0, "overlay", 70, 100), p(1, "base", 71, 100)])
        #expect(GhostImporter.animationBases(shell([always]))[0] == 40)
        #expect(GhostImporter.animationBases(shell([runonce]))[0] == 51)
        #expect(GhostImporter.animationBases(shell([blink]))[0] == nil)
        #expect(GhostImporter.animationBases(shell([overlayFirst]))[0] == nil)
        // A runonce that starts itself again is a loop; a loop wins over a runonce played before it
        let restarts = SerikoAnimation(id: 3, intervals: ["runonce"], argument: nil, patterns: [p(0, "base", 80, 100), p(1, "base", 81, 100), p(2, "start", 3, 0, targets: [3])])
        #expect(GhostImporter.animationBases(shell([restarts]))[0] == 80)
        var loop = always
        loop.id = 5
        #expect(GhostImporter.animationBases(shell([runonce, loop]))[0] == 40)
    }

    @Test func wornPartsAreDrawnAndOthersDontPlay() {
        let bangs = SerikoAnimation(id: 350, intervals: ["bind"], argument: nil, patterns: [p(0, "overlay", 8000, 0, x: 3, y: 4)])
        let tail = SerikoAnimation(id: 351, intervals: ["bind", "always"], argument: nil, patterns: [p(0, "overlay", 8100, 100)])
        let player = SerikoPlayer(shell: shell([blink, bangs, tail]), surface: 0, now: t0, random: { 0.9 })
        #expect(player.layers.map(\.surface) == [0])
        player.worn = [350, 351]
        player.advance(to: Date())
        #expect(player.layers.contains(.init(surface: 8000, x: 3, y: 4, method: "overlay")))
        #expect(player.isRunning(351))
        player.worn = [351]
        #expect(!player.layers.map(\.surface).contains(8000))
    }

    /// As Toxic Waltz's sways: two exclusive animations never run together, and a blink waits for them
    @Test func exclusiveAnimationsPlayAlone() {
        let sway = { (id: Int) in
            SerikoAnimation(id: id, intervals: ["never"], argument: nil,
                            patterns: [p(0, "base", 100 + id, 100), p(1, "base", 0, 100), p(2, "start", -1, 0, targets: [1])],
                            options: ["exclusive"])
        }
        let bob = SerikoAnimation(id: 2, intervals: ["always"], argument: nil, patterns: [p(0, "move", 0, 100, y: -2)])
        let player = SerikoPlayer(shell: shell([blink, bob, sway(3), sway(4)]), surface: 0, now: t0, random: { 0 })
        #expect(player.isRunning(2))
        player.start(3, now: at(0))
        // It stopped the loop; the other sway and the blink wait
        #expect(player.isRunning(3) && !player.isRunning(2))
        player.start(4, now: at(0.05))
        player.start(1, now: at(0.05))
        #expect(!player.isRunning(4) && !player.isRunning(1))
        // Its chances aren't rolled meanwhile either
        player.advance(to: at(0.15))
        #expect(player.layers.map(\.surface) == [103])
        // It ends (its last frame asks for the blink): the ones waiting start, and the loop again
        player.advance(to: at(0.25))
        #expect(!player.isRunning(3))
        #expect(player.isRunning(4) && !player.isRunning(1) && !player.isRunning(2))
        player.advance(to: at(0.55))
        #expect(!player.isRunning(4))
        #expect(player.isRunning(2) || player.isRunning(1))
    }
}

#if canImport(UIKit)
/// Characters take as much room on the stage as they draw, not their images' see-through margins
struct StageSizeTests {
    @Test func marginsAreMeasured() async throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("stage-size-\(UUID().uuidString)")
        let dir = group.appendingPathComponent("Ghosts/Sizer/shells/master")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        func draw(_ name: String, width: CGFloat, filled: CGRect) throws {
            let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: 50), format: format).image { c in
                UIColor.red.setFill()
                c.fill(filled)
            }
            try image.pngData()?.write(to: dir.appendingPathComponent(name))
        }
        try draw("surface0.png", width: 100, filled: CGRect(x: 30, y: 10, width: 30, height: 40))
        try draw("surface10.png", width: 80, filled: CGRect(x: 0, y: 40, width: 40, height: 10))
        let assets = try #require(StageAssets(ghost: "Sizer", shell: "master", groupURL: group))
        let sakura = StageCharacter(index: 0, assets: assets), kero = StageCharacter(index: 1, assets: assets)
        #expect(sakura.margins == (30, 40) && sakura.visibleWidth == 30)
        #expect(kero.margins == (0, 40) && kero.visibleWidth == 40)

        // Moved characters keep their spot (per ghost), within the stage and never below the floor
        let defaults = UserDefaults(suiteName: "places-\(UUID().uuidString)")!
        let model = try #require(await MainActor.run { StageModel(ghost: "Sizer", defaults: defaults, groupURL: group) })
        await MainActor.run {
            model.move(0, by: CGSize(width: -30, height: 20), within: CGSize(width: 100, height: 50))
            model.move(0, by: CGSize(width: -200, height: -80), within: CGSize(width: 100, height: 50))
        }
        let place = await MainActor.run { model.places[0] }
        #expect(place == CGSize(width: -100, height: -50))
        await MainActor.run { model.putBack() }
        #expect(await MainActor.run { model.places.isEmpty })
    }
}
#endif

/// Scripts as the stage reads them (Stage_Plan.md phase C)
struct ScriptTokenTests {
    @Test func tagsBecomeTokensInOrder() {
        let tokens = ScriptToken.tokens(#"\0\s[5]Hi\w5 there\n[half]\_qquick\_q\1\b[2]\f[bold,1]Kit\_a[OnNews,x]news\_a\x\q[Yes,OnYes,1]\![open,inputbox,OnName,-1,Alex]\![timerraise,3000,1,OnLater,a]\![anim,start,7]\i[8]\j[https://example.com]\e ignored"#)
        #expect(tokens == [
            .speaker(0), .surface(5), .text("Hi"), .wait(0.25), .text(" there"), .newline(percent: 50), .quick(nil), .text("quick"),
            .quick(nil), .speaker(1), .balloon(2), .font("bold,1"), .text("Kit"), .anchorStart(id: "OnNews", arguments: ["x"]),
            .text("news"), .anchorEnd, .waitForClick, .choice(label: "Yes", id: "OnYes", arguments: ["1"]),
            .input(kind: "inputbox", id: "OnName", arguments: ["-1", "Alex"]),
            .timerRaise(delay: 3, repeats: 1, event: "OnLater", references: ["a"]), .animation(["start", "7"]), .startAnimation(8),
            .link(URL(string: "https://example.com")!), .end,
        ])
    }

    @Test func commandArgumentsKeepQuotedCommas() {
        #expect(ScriptToken.arguments(#"open,inputbox,"A, B",--text="x""y""#) == ["open", "inputbox", "A, B", #"--text=x"y"#])
        #expect(ScriptToken.tokens(#"\![open,browser,https://example.com/a]"#) == [.link(URL(string: "https://example.com/a")!)])
        #expect(ScriptToken.tokens(#"\![quicksection,false]\![stage,clearall]\C"#) == [.quick(false), .clearAll, .appendMode])
    }

    @Test func importedLinesPlayAsScripts() {
        var line = GhostConversation(turns: [GhostTurn(character: 0, text: "[SURF:surface5][FONT:bold,1]Hi[WAIT:300][PAGE]Again\n[GAP:50]x"),
                                             GhostTurn(character: 1, text: "[SET:a=1][BALLOON:2]Yo")],
                                     charA_surface: "surface0", charB_surface: "surface10")
        line.choices = [GhostChoice(label: "Sure, fine", id: "Yes")]
        #expect(SakuraScript.script(from: line)
            == #"\0\s[5]\f[bold,1]Hi\_w[300]\![stage,clearall]Again\n\n[50]x\1\b[2]Yo\n\q[Sure  fine,Yes]\e"#)
    }
}

/// The stage's script player, without printing delays
@MainActor
struct ScriptPlayerTests {
    func played(_ script: String, configure: (ScriptPlayer) -> Void = { _ in }) async -> ScriptPlayer {
        let player = ScriptPlayer()
        player.characterDelay = 0
        configure(player)
        player.play(script)
        for _ in 0..<200 where player.isPlaying || player.waitingForClick {
            if player.waitingForClick { player.tap() }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return player
    }

    func text(_ balloon: ScriptPlayer.Balloon?) -> String { balloon?.pieces.map { $0.gap != nil ? "¶" : $0.text }.joined() ?? "" }

    @Test func textGoesToEachSpeakersBalloon() async {
        let player = await played(#"\0Hello\1Hi\0\n[half]Again\c Fresh\x\1\b[4]Bye\e"#)
        #expect(text(player.balloons[0]) == " Fresh")
        // Speaking again after the other character: a new line
        #expect(text(player.balloons[1]) == "Hi\nBye")
        #expect(player.balloons[1]?.balloonID == 4)
        #expect(!player.isPlaying)
    }

    @Test func fontsLinksAndInputs() async {
        var finished: Bool?
        let player = await played(#"\0\f[bold,1]Big\f[default] \_a[OnNews]news\_a \q[Yes,OnYes]\![open,inputbox,OnName,-1,Kit]\e"#) {
            $0.onFinished = { finished = $0 }
        }
        let pieces = player.balloons[0]?.pieces ?? []
        #expect(pieces.first?.text == "Big" && pieces.first?.style.bold == true)
        #expect(player.links == [.anchor(words: "news", id: "OnNews", arguments: []), .choice(label: "Yes", id: "OnYes", arguments: [])])
        #expect(pieces.first { $0.text == "news" }?.link == 0)
        #expect(player.input == StageInput(id: "OnName", kind: "inputbox", text: "Kit", character: 0))
        #expect(finished == true)
    }

    @Test func aNewScriptReplacesTheOnePlaying() async {
        let player = ScriptPlayer()
        player.characterDelay = 0.05
        player.play(#"\0A long line that takes a while to print\e"#)
        try? await Task.sleep(for: .milliseconds(30))
        player.characterDelay = 0
        player.play(#"\0Short\e"#)
        for _ in 0..<100 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(text(player.balloons[0]) == "Short")
    }
}

/// The stage's ghost menu and the scripts that switch ghosts
struct StageMenuTests {
    @Test func siteListsReadAsSSPWritesThem() {
        let resource = "Home\u{1}https://example.com\u{1}banner.png\u{1}\\0Off you go.\u{2}-\u{1}-\u{2}Local\u{1}file:///x\u{2}Blog\u{1}http://blog.example.com"
        let sites = GhostSite.list(resource)
        #expect(sites.map(\.name) == ["Home", "Blog"])
        #expect(sites.first?.talk == "\\0Off you go." && sites.last?.talk == nil)
        #expect(GhostSite.list(nil).isEmpty && GhostSite.list("").isEmpty)
    }

    @Test func scriptsChangeAndCallGhosts() {
        #expect(ScriptToken.tokens(#"\![change,ghost,Sora]\![call,ghost,"Mr. Beaver"]\![change,shell,winter]"#)
            == [.changeGhost("Sora", call: false), .changeGhost("Mr. Beaver", call: true), .changeShell("winter")])
    }

    @MainActor @Test func scriptsThatShowNothingOpenTheMenuInstead() {
        #expect(StageModel.shows(#"\0\s[5]Hello\e"#))
        #expect(StageModel.shows(#"\0\q[Yes,OnYes]\e"#))
        #expect(!StageModel.shows(#"\0\s[5]\e"#))
    }
}

/// Closing the gap with SSP (todo.md): hit areas, timeouts, the cursor, alignment, more characters
struct StageFidelityTests {
    @Test func hitAreasOfEveryShape() {
        func area(_ line: String) -> SerikoRegion { SerikoRegion.line(line)!.region }
        let none: (String, Int, Int) -> (Int, Int, Int)? = { _, _, _ in nil }
        #expect(area("collisionex0,Head,rect,10,10,50,40").contains(x: 20, y: 20, pixel: none))
        #expect(!area("collisionex0,Head,rect,10,10,50,40").contains(x: 60, y: 20, pixel: none))
        #expect(area("collisionex1,Face,ellipse,0,0,100,50").contains(x: 50, y: 25, pixel: none))
        #expect(!area("collisionex1,Face,ellipse,0,0,100,50").contains(x: 2, y: 2, pixel: none))
        #expect(area("collisionex2,Eye,circle,50,50,10").contains(x: 55, y: 55, pixel: none))
        let triangle = area("collisionex3,Tri,polygon,0,0,100,0,0,100")
        #expect(triangle.contains(x: 20, y: 20, pixel: none) && !triangle.contains(x: 80, y: 80, pixel: none))
        let region = area("collisionex4,Balloon,region,parts\\mask.png,140,0,255")
        #expect(region.file == "parts\\mask.png" && region.values == [140, 0, 255])
        #expect(region.contains(x: 1, y: 1, pixel: { _, _, _ in (140, 0, 255) }))
        #expect(!region.contains(x: 1, y: 1, pixel: { _, _, _ in (0, 0, 0) }))
        // On an animation
        let (animation, onAnimation) = SerikoRegion.line("animation2000.collisionex0,Balloon_Shy,region,collision_0_shy.png,140,000,255")!
        #expect(animation == 2000 && onAnimation.part == "Balloon_Shy")
        #expect(SerikoRegion.line("collision0,1,2,3,4,Head") == nil)
    }

    @Test func surfacesKeepHitAreasAndOldFilesStillRead() throws {
        let shell = SerikoShell.parse([([0], "collisionex0,Head,circle,5,5,5"), ([0], "animation1.interval,always"),
                                       ([0], "animation1.pattern0,overlay,5,0,0,0"), ([0], "animation1.collisionex0,Hat,rect,0,0,9,9")])
        #expect(shell.regions(for: 0).map(\.part) == ["Head"])
        #expect(shell.animations(for: 0).first?.regions.map(\.part) == ["Hat"])
        // seriko.json from before hit areas were kept
        let old = #"{"surfaces":{"0":[{"id":1,"intervals":["always"],"patterns":[]}]}}"#
        let decoded = try JSONDecoder().decode(SerikoShell.self, from: Data(old.utf8))
        #expect(decoded.animations(for: 0).first?.id == 1 && decoded.regions.isEmpty)
    }

    @MainActor @Test func ghostsHearOthersAsSSPTellsThem() async {
        let speaker = StageSpeaker(ghost: "Emily", sakura: "Emily", event: "OnMouseClick", references: ["0", "0", "0", "0", "Head"])
        #expect(speaker.references(script: "\\0Hi.") == ["Emily", "Emily", "", "OnMouseClick", "\\0Hi.", "0\u{1}0\u{1}0\u{1}0\u{1}Head"])
        #expect(ScriptToken.tokens(#"\![set,otherghosttalk,before]"#) == [.option("otherghosttalk", "before")])
        #expect(LinesBrain.hears("After") && !LinesBrain.hears("false"))
        // The setting reaches the stage while the script plays
        let player = ScriptPlayer()
        player.characterDelay = 0
        var heard: String?
        player.onHearOthers = { heard = $0 }
        player.play(#"\0\![set,otherghosttalk,true]Listening.\e"#)
        for _ in 0..<50 where heard == nil { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(heard == "true")
    }

    @Test func timeoutsCursorAndSoundTokens() {
        #expect(ScriptToken.tokens(#"\![set,choicetimeout,5000]\![set,balloontimeout,0]\_l[0,90]\_l[@20,]\_v[a.wav]\8[b.wav]\![sound,loop,c.mp3]\![sound,stop]"#)
            == [.option("choicetimeout", "5000"), .option("balloontimeout", "0"), .cursor(x: "0", y: "90"), .cursor(x: "@20", y: ""),
                .sound("play", "a.wav"), .sound("play", "b.wav"), .sound("loop", "c.mp3"), .sound("stop", "")])
        #expect(ScriptPlayer.cursorValue("@20", from: 10) == 30 && ScriptPlayer.cursorValue("90", from: 10) == 90)
        #expect(ScriptPlayer.cursorValue("", from: 10) == nil)
    }

    @Test func ghostsHearWhenTheBatteryRunsLow() {
        var battery = StageBattery()
        #expect(battery.check(level: 0.5, charging: false) == nil)
        #expect(battery.check(level: 0.19, charging: false)?.id == "OnBatteryLow")
        #expect(battery.check(level: 0.19, charging: false)?.references == nil)
        #expect(battery.check(level: 0.09, charging: false)?.references == ["9", "-1"])
        #expect(battery.check(level: 0.08, charging: false) == nil)
        // Charging starts it over
        #expect(battery.check(level: 0.08, charging: true) == nil)
        #expect(battery.check(level: 0.15, charging: false)?.id == "OnBatteryLow")
        #expect(battery.check(level: -1, charging: false) == nil)
    }

    @Test func widgetTimersAreNotedForALaterRound() {
        let defaults = UserDefaults(suiteName: "timers-\(UUID().uuidString)")!
        let now = Date(timeIntervalSinceReferenceDate: 0)
        GhostEngineSession.noteTimers(in: #"\0Later.\![timerraise,5000,2,OnRemind,a,b]\![timerraise,600000,0,OnHourly]\e"#,
                                      ghost: "G", defaults: defaults, now: now)
        let timers = GhostEngineSession.timers("G", defaults: defaults)
        // Five seconds is sooner than the widget can look: a minute
        #expect(timers.map(\.event) == ["OnRemind", "OnHourly"])
        #expect(timers[0].every == 60 && timers[0].left == 2 && timers[0].references == ["a", "b"])
        #expect(timers[1].every == 600 && timers[1].left == GhostEngineSession.mostRepeats)
        #expect(GhostEngineSession.nextTimer("G", defaults: defaults) == now.addingTimeInterval(60))
        // Set again it starts over; a delay of 0 stops it
        GhostEngineSession.noteTimers(in: #"\![timerraise,0,1,OnRemind]"#, ghost: "G", defaults: defaults, now: now)
        #expect(GhostEngineSession.timers("G", defaults: defaults).map(\.event) == ["OnHourly"])
    }

    @Test func questionsFromTheWidgetWaitForTheApp() {
        let defaults = UserDefaults(suiteName: "questions-\(UUID().uuidString)")!
        let asked = PendingInput(ghost: "Mallek Adalov", kind: "inputbox", boxID: "OnFood", text: "", question: "Favourite food?", date: Date())
        PendingInput.save(asked, defaults: defaults)
        // The latest question per ghost
        PendingInput.save(PendingInput(ghost: "Mallek Adalov", kind: "inputbox", boxID: "OnColour", text: "", question: "Colour?", date: Date()), defaults: defaults)
        #expect(PendingInput.all(defaults: defaults).map(\.boxID) == ["OnColour"])
        // Old ones are dropped
        #expect(PendingInput.all(defaults: defaults, now: Date().addingTimeInterval(PendingInput.lifetime + 1)).isEmpty)
        asked.send("pie, with cream", defaults: defaults)
        #expect(PendingInput.all(defaults: defaults).isEmpty)
        let id = defaults.string(forKey: "widgetChoice.Mallek Adalov") ?? ""
        #expect(id.hasPrefix(PendingInput.answerPrefix) && id.contains(SakuraScript.choiceSeparator) && id.hasSuffix("pie, with cream"))
    }

    @Test func widgetChangesWaitForTheNextRound() {
        let defaults = UserDefaults(suiteName: "changes-\(UUID().uuidString)")!
        GhostEngineSession.noteChanges(in: #"\0Changing.\![change,shell,"summer"]\![change,ghost,Mayura]\![call,ghost,Nini-tan]\e"#,
                                       ghost: "G", defaults: defaults)
        #expect(defaults.dictionary(forKey: GhostEngineSession.changeKey("G")) as? [String: String] == ["shell": "summer", "ghost": "Mayura"])
    }

    @Test func dressUpAsTheShellDescribesIt() {
        let dress = ShellDressUp.parse("""
            sakura.bindoption.group,Bangs,mustselect
            sakura.bindgroup350.name,Bangs,Straight
            sakura.bindgroup351.name,Bangs,Parted
            sakura.bindgroup351.default,1
            sakura.bindoption.group,Hat,multiple
            sakura.bindgroup360.name,Hat,Bow
            sakura.bindgroup361.name,Hat,Flower
            kero.bindgroup10.name,Scarf,Red
            kero.bindgroup10.default,1
            """)
        #expect(dress.categories(character: 0) == ["Bangs", "Hat"])
        #expect(dress.defaults(character: 0) == [351] && dress.defaults(character: 1) == [10])
        let straight = dress.parts.first { $0.id == 350 }!, parted = dress.parts.first { $0.id == 351 }!
        // One part of a category at a time; a mustselect category keeps its last one
        #expect(dress.wearing(straight, true, in: [351]) == [350])
        #expect(dress.wearing(parted, false, in: [351]) == [351])
        // A multiple category takes several
        let bow = dress.parts.first { $0.id == 360 }!, flower = dress.parts.first { $0.id == 361 }!
        #expect(dress.wearing(flower, true, in: dress.wearing(bow, true, in: [])) == [360, 361])
        #expect(ScriptToken.tokens(#"\![bind,Hat,Bow,0]\![bind,Hat]"#) == [.bind(category: "Hat", part: "Bow", value: "0"), .bind(category: "Hat", part: "", value: nil)])
    }

    @Test func choicesKeepTheirTimeout() {
        let timed = SakuraScript.conversation(#"\0\![set,choicetimeout,8000]Pick.\n\q[A,OnA]\e"#, keepChoiceArguments: true)
        #expect(timed.choiceTimeout == 8)
        #expect(SakuraScript.conversation(#"\0\*Pick.\q[A,OnA]\e"#).choiceTimeout == 0)
        #expect(SakuraScript.conversation(#"\0Pick.\q[A,OnA]\e"#).choiceTimeout == nil)
        // Only a line with choices has one
        #expect(SakuraScript.conversation(#"\0\*Hi.\e"#).choiceTimeout == nil)
        #expect(timed.mapTexts { $0 }.choiceTimeout == 8)
        let data = try! JSONEncoder().encode(timed)
        #expect(try! JSONDecoder().decode(GhostConversation.self, from: data).choiceTimeout == 8)
    }

    @Test func fontsByNameAndRaisedText() {
        var style = FontStyle()
        style.apply("name,ＭＳ ゴシック,Arial")
        #expect(style.face == "Hiragino Sans")
        style.apply("name,Some Font Nobody Has")
        #expect(style.face == nil)
        style.apply("name,Comic Sans MS")
        style.apply("sup,true")
        #expect(style.position == 1)
        style.apply("sub,1")
        #expect(style.position == -1)
        // A page that carries on in the style starts with all of it
        var carried = FontStyle()
        carried.apply(String(style.marker.dropFirst("[FONT:".count).dropLast()))
        #expect(carried == style)
        style.apply("sub,false")
        #expect(style.position == 0)
        style.apply("default")
        #expect(style.face == nil && style.position == 0)
    }

    @Test func linesKeepTheirAlignment() {
        let text = "[FONT:align,center]Menu\n[FONT:align,left]One\nTwo"
        #expect(StyledText.isAligned(text) && !StyledText.isAligned("Plain\ntext"))
        let lines = StyledText.paragraphs(text, size: 12)
        #expect(lines.map { String($0.text.characters) } == ["Menu", "One", "Two"])
        #expect(lines.map(\.align) == ["center", nil, nil])
    }

    @Test func alignmentIsAFontStyle() {
        var style = FontStyle()
        style.apply("align,center")
        #expect(style.align == "center")
        var copy = FontStyle()
        copy.apply(String(style.marker.dropFirst(6).dropLast()))
        #expect(copy == style)
        style.apply("align,left")
        #expect(style.align == nil)
    }
}

@MainActor
struct StagePlayerFidelityTests {
    @Test func choicesTimeOutWhenTheScriptSaysSo() async {
        let player = ScriptPlayer()
        player.characterDelay = 0
        var timedOut = false
        player.onChoiceTimeout = { timedOut = true }
        player.play(#"\0\![set,choicetimeout,100]Pick.\q[Yes,OnYes]\e"#)
        for _ in 0..<100 where !timedOut { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(timedOut && player.balloons.isEmpty)
    }

    @Test func balloonsTimeOutAndCanBeClosed() async {
        let player = ScriptPlayer()
        player.characterDelay = 0
        var events = [String]()
        player.onBalloonTimeout = { events.append("timeout") }
        player.onBalloonClose = { events.append("close") }
        player.play(#"\0\![set,balloontimeout,100]Hi.\e"#)
        for _ in 0..<100 where events.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        player.play(#"\0Again.\e"#)
        for _ in 0..<50 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        player.tap()
        #expect(events == ["timeout", "close"])
    }

    @MainActor @Test func aStuckCallIsLeftBehind() async {
        let quick = await StageModel.within(1) { "bye" }
        #expect(quick == "bye")
        let started = Date()
        let stuck: String?? = await StageModel.within(0.1) {
            try? await Task.sleep(for: .seconds(5))
            return "late"
        }
        #expect(stuck == nil)
        #expect(Date().timeIntervalSince(started) < 2)
    }

    @Test func picturesInTheBalloon() async {
        #expect(ScriptToken.tokens(#"\_b[kinger.png,85,40]\_b[img\update0.png,inline,--option=use_self_alpha]"#)
                == [.image(file: "kinger.png", inline: false, x: 85, y: 40), .image(file: #"img\update0.png"#, inline: true, x: 0, y: 0)])
        let player = ScriptPlayer()
        player.characterDelay = 0
        player.play(#"\0\_b[kinger.png,85,40]Update \_b[up.png,inline]ready.\e"#)
        for _ in 0..<50 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        let balloon = player.balloons[0]
        #expect(balloon?.images == [ScriptPlayer.BalloonImage(file: "kinger.png", x: 85, y: 40)])
        #expect(balloon?.pieces.map { $0.image ?? $0.text } == ["Update ", "up.png", "ready."])
        // A balloon with only a picture isn't empty
        #expect(ScriptPlayer.Balloon(images: [.init(file: "a.png", x: 0, y: 0)]).isEmpty == false)
    }

    @Test func charactersPastTheMainTwoAreAskedFor() async {
        let player = ScriptPlayer()
        player.characterDelay = 0
        var asked = [Int]()
        player.onCharacter = { asked.append($0) }
        player.play(#"\p[2]\s[20]Third.\p[3]Fourth.\e"#)
        for _ in 0..<50 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(asked == [2, 3])
        #expect(player.balloons[2]?.pieces.map(\.text).joined() == "Third.")
    }
}

@MainActor
struct BalloonPlacementTests {
    @Test func surfacesKeepTheirBalloonOffsets() {
        #expect(SerikoShell.balloonOffsetLine("sakura.balloon.offsetx,72")! == ("0.x", 72))
        #expect(SerikoShell.balloonOffsetLine("kero.balloon.offsety, 200")! == ("1.y", 200))
        #expect(SerikoShell.balloonOffsetLine("char3.balloon.offsetx,-5")! == ("3.x", -5))
        #expect(SerikoShell.balloonOffsetLine("balloon.offsety,10")! == ("*.y", 10))
        #expect(SerikoShell.balloonOffsetLine("sakura.balloon.offsetx,center") == nil)
        let shell = SerikoShell.parse([([0, 1], "sakura.balloon.offsetx,72"), ([10], "kero.balloon.offsety,200"), ([10], "balloon.offsetx,4")])
        #expect(shell.balloonOffset(surface: 1, character: 0, axis: "x") == 72)
        #expect(shell.balloonOffset(surface: 10, character: 1, axis: "y") == 200)
        #expect(shell.balloonOffset(surface: 10, character: 1, axis: "x") == 4)
        #expect(shell.balloonOffset(surface: 2, character: 0, axis: "x") == nil)
        // Saved and read back
        let back = try? JSONDecoder().decode(SerikoShell.self, from: JSONEncoder().encode(shell))
        #expect(back == shell)
    }

    @Test func scriptsMoveTheBalloon() async {
        #expect(ScriptToken.tokens(#"\![set,balloonoffset,@10,-50]\![set,balloonalign,top]"#)
                == [.balloonOffset(x: "@10", y: "-50"), .option("balloonalign", "top")])
        let player = ScriptPlayer()
        player.characterDelay = 0
        player.play(#"\1\![set,balloonoffset,@10,-50]\![set,balloonalign,top]Hi.\e"#)
        for _ in 0..<50 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        let placement = player.placements[1]
        #expect(placement?.align == "top")
        #expect(placement?.offset(shell: CGPoint(x: 30, y: 200)) == CGPoint(x: 40, y: -50))
        // Kept for the next script, until the ghost leaves
        player.play(#"\1Again.\e"#)
        #expect(player.placements[1]?.align == "top")
        player.play(#"\1\![set,balloonalign,none]\e"#)
        for _ in 0..<50 where player.isPlaying { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(player.placements[1]?.align == nil)
    }

    @Test func balloonsGoBesideTheirCharacters() {
        let bounds = CGSize(width: 1000, height: 700), balloon = CGSize(width: 300, height: 150)
        let sakura = CGRect(x: 600, y: 300, width: 300, height: 400)
        // Left of the main character, its top right at the image's top left, moved in and down by the offset
        #expect(StageStage.balloonOrigin(size: balloon, beside: sakura, offset: CGPoint(x: 40, y: 20), align: "left", in: bounds, top: 56)
                == CGPoint(x: 340, y: 320))
        // Right of the partner, moved in by the offset
        let kero = CGRect(x: 100, y: 450, width: 200, height: 250)
        #expect(StageStage.balloonOrigin(size: balloon, beside: kero, offset: CGPoint(x: 10, y: 0), align: "right", in: bounds, top: 56)
                == CGPoint(x: 290, y: 450))
        // Above it, centred
        #expect(StageStage.balloonOrigin(size: balloon, beside: kero, offset: .zero, align: "top", in: bounds, top: 56)
                == CGPoint(x: 50, y: 300))
        // No room on the left: on the right instead
        let near = CGRect(x: 100, y: 300, width: 200, height: 400)
        #expect(StageStage.balloonOrigin(size: balloon, beside: near, offset: .zero, align: "left", in: bounds, top: 56).x == 300)
        // Kept on screen, below the toolbar and above the bottom
        #expect(StageStage.balloonOrigin(size: balloon, beside: kero, offset: CGPoint(x: 0, y: 400), align: "right", in: bounds, top: 56).y == 550)
        #expect(StageStage.balloonOrigin(size: balloon, beside: sakura, offset: CGPoint(x: 0, y: -400), align: "left", in: bounds, top: 56).y == 56)
    }
}

struct StageKeyTests {
    @Test func keysAreNamedAsSSPNamesThem() {
        #expect(StageKeys.references(.upArrow, characters: "") == ["up", "38"])
        #expect(StageKeys.references(.return, characters: "\r") == ["return", "13"])
        #expect(StageKeys.references(KeyEquivalent("T"), characters: "T") == ["t", "84"])
        #expect(StageKeys.references(KeyEquivalent("5"), characters: "5") == ["5", "53"])
        #expect(StageKeys.references(KeyEquivalent("?"), characters: "?") == ["?", "0"])
    }
}

struct SSTPTests {
    @Test func requestsAreRead() throws {
        let text = "NOTIFY SSTP/1.1\r\nSender: tester\r\nEvent: OnTest\r\nReference1: b\r\nReference0: a\r\nIfGhost: Nini-tan,Tamachan\r\nScript: \\0Hi.\\e\r\nIfGhost: Mayura\r\nScript: \\0Yo.\\e\r\nCharset: UTF-8\r\n\r\n"
        let request = try #require(SSTPRequest.parse(text))
        #expect(request.method == "NOTIFY" && request.version == "SSTP/1.1")
        #expect(request.value("event") == "OnTest")
        #expect(request.references == ["a", "b"])
        #expect(request.ghostScripts.map(\.names) == [["Nini-tan", "Tamachan"], ["Mayura"]])
        #expect(request.ghostScripts.map(\.script) == [#"\0Hi.\e"#, #"\0Yo.\e"#])
        #expect(request.plainScript == nil)
        let send = try #require(SSTPRequest.parse("SEND SSTP/1.4\r\nScript: \\0Hello\\e\r\n\r\n"))
        #expect(send.plainScript == #"\0Hello\e"#)
        #expect(SSTPRequest.parse("GET / HTTP/1.1\r\n\r\n") == nil)
        #expect(SSTPResponse.ok.text == "SSTP/1.4 200 OK\r\nCharset: UTF-8\r\n\r\n")
        #expect(SSTPResponse(code: 200, body: "Mayura").text == "SSTP/1.4 200 OK\r\nCharset: UTF-8\r\n\r\nMayura\r\n\r\n")
    }

    @Test func linksAreRequests() throws {
        let url = try #require(URL(string: "ukagaka://notify?event=OnHello&reference0=a%20b&IfGhost=Mayura&script=%5C0Hi%5Ce"))
        let request = try #require(SSTPRequest(link: url))
        #expect(request.method == "NOTIFY")
        #expect(request.value("Event") == "OnHello")
        #expect(request.references == ["a b"])
        #expect(request.ghostScripts.map(\.script) == [#"\0Hi\e"#])
        #expect(SSTPRequest(link: try #require(URL(string: "ukagaka://delete?x=1"))) == nil)
        #expect(SSTPRequest(link: try #require(URL(string: "https://send?script=x"))) == nil)
    }

    @Test func sentScriptsMakeNoNetworkCalls() {
        #expect(SSTPRequest.harmless(#"\0Hi\![execute,http-get,"https://x.test/a]b"]\![ execute , http-post,https://x.test]\j[https://x.test]\e"#)
                == #"\0Hi\j[https://x.test]\e"#)
    }

    @Test func linksCantActForTheUser() throws {
        let url = try #require(URL(string: "ukagaka://send?script=x"))
        let link = try #require(SSTPRequest(link: url))
        #expect(link.fromLink)
        #expect(SSTPRequest.harmless(#"\0Hi\![change,ghost,Mayura]\![call,ghost,"A, B"]\![open,browser,https://x.test]\![raiseother,A,OnX]\![bind,hat,red,1]\j[https://x.test]\e"#, fromLink: true)
                == #"\0Hi\![bind,hat,red,1]\j[https://x.test]\e"#)
        // From this device's programs, only network calls are taken out
        #expect(SSTPRequest.harmless(#"\![change,ghost,Mayura]"#) == #"\![change,ghost,Mayura]"#)
        #expect(SSTPRequest.actsForTheUser("OnChoiceSelect") && SSTPRequest.actsForTheUser("OnMouseClick"))
        #expect(!SSTPRequest.actsForTheUser("OnHello") && !SSTPRequest.actsForTheUser("OnMusicPlay"))
    }

    @Test func aGhostQuitsAfterItsScript() {
        #expect(ScriptToken.tokens(#"\0Bye\w9\-"#) == [.speaker(0), .text("Bye"), .wait(0.45), .quit])
    }

    @Test func ghostsRaiseEventsInOthers() {
        #expect(ScriptToken.tokens(#"\![raiseother,Mayura,OnHello,1,2]\![notifyother,__SYSTEM_ALL_GHOST__,OnNews]"#)
                == [.raiseOther(ghost: "Mayura", event: "OnHello", references: ["1", "2"], notify: false),
                    .raiseOther(ghost: "__SYSTEM_ALL_GHOST__", event: "OnNews", references: [], notify: true)])
    }
}

struct StageNetworkTests {
    @Test func httpcCutsBetweenItsMarkers() {
        let page = "<td>牡羊座</td><td><font>Lucky day</td></tr>"
        #expect(StageNetwork.cut(page, from: "牡羊座</td><td><font>", to: "</td></tr>") == "Lucky day")
        #expect(StageNetwork.cut(page, from: "missing", to: nil) == "")
        #expect(StageNetwork.cut("abc", from: nil, to: nil) == "abc")
    }

    @Test func executeReadsItsOptions() throws {
        let get = try #require(StageNetwork.Execution("http-get", ["https://example.com/search", "p=SSP Ukagaka", "--async=OnFound"]))
        #expect(get.request.url?.absoluteString == "https://example.com/search?p=SSP%20Ukagaka")
        #expect(get.file == "search")
        #expect(get.event(succeeded: true) == "OnFound" && get.event(succeeded: false) == "OnFoundFailure")
        let post = try #require(StageNetwork.Execution("http-post", ["https://example.com/", "a=1&b=x y", "--file=out.txt", "--async=7"]))
        #expect(post.request.httpMethod == "POST")
        #expect(post.request.httpBody == Data("a=1&b=x%20y".utf8))
        #expect(post.file == "out.txt" && post.id == "7")
        #expect(post.event(succeeded: true) == "OnExecuteHTTPComplete" && post.event(succeeded: false) == "OnExecuteHTTPFailure")
        // Only web addresses
        #expect(StageNetwork.Execution("http-get", ["file:///etc/passwd"]) == nil)
        #expect(ScriptToken.tokens(#"\![execute,http-get,https://example.com/,--async=OnX]"#) == [.execute("http-get", ["https://example.com/", "--async=OnX"])])
    }
}

struct StageBlnTests {
    static let sample = """
        //やっこ
        [yakko_01]
        position,righttop
        skin,..\\skins\\yak_01.png
        offsetx,-350
        offsety,250
        disparea.top, 21
        disparea.bottom, 117
        disparea.left, 13
        disparea.right, 151
        font.color,000000
        action.method, sinwave
        action.reference1, 5
        action.reference2, 8000

        [head]
        position,sakura
        skin,..\\skins\\rollhead.png
        offset.x,-275
        slide.vy,-70
        slide.autostop,5000
        life,5000
        clickerase,off
        """

    @Test func entriesAreRead() throws {
        let entries = StageBln.parse(Self.sample)
        let yakko = try #require(entries["yakko_01"])
        #expect(yakko.position == "righttop" && yakko.skin == #"..\skins\yak_01.png"#)
        #expect(yakko.offset == CGPoint(x: -350, y: 250))
        #expect(yakko.area == CGRect(x: 13, y: 21, width: 138, height: 96))
        #expect(yakko.color == "#000000" && yakko.life == nil && yakko.clickErase)
        #expect(yakko.wave?.height == 5 && yakko.wave?.period == 8)
        let head = try #require(entries["head"])
        #expect(head.life == 5 && !head.clickErase && head.slide == CGPoint(x: 0, y: -70) && head.slideFor == 5)
        // Sliding stops at its autostop
        let start = Date()
        #expect(abs(StageBlnLayer.motion(head, since: start, now: start.addingTimeInterval(9)).y + 3500) < 0.01)
    }

    @Test func textAndPlaces() {
        #expect(StageBln.plain(#"零時どす～。\n\n日付も\w4変わりましたえ～。"#) == "零時どす～。\n\n日付も変わりましたえ～。")
        var d = StageBln.Definition()
        d.position = "righttop"
        let bounds = CGSize(width: 400, height: 800)
        #expect(StageBln.origin(d, size: CGSize(width: 100, height: 50), offset: CGPoint(x: -350, y: 250), in: bounds, beside: nil) == CGPoint(x: 50, y: 250))
        d.position = "rightbottom"
        #expect(StageBln.origin(d, size: CGSize(width: 100, height: 50), offset: CGPoint(x: -250, y: 0), in: bounds, beside: nil) == CGPoint(x: 150, y: 750))
        d.position = "center"
        #expect(StageBln.origin(d, size: CGSize(width: 100, height: 50), offset: .zero, in: bounds, beside: nil) == CGPoint(x: 150, y: 375))
    }
}

/// Day and Night: the light behind the stage and the widget through the day
struct DayCycleTests {
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: hour, minute: minute))! }

    @Test func middayIsAsItIs() {
        #expect(DayCycle.light(at: at(12), calendar: calendar) == .day)
    }

    @Test func nightIsDarkAndBlue() {
        let night = DayCycle.light(at: at(2), calendar: calendar)
        #expect(night.red < 0.5 && night.green < 0.5)
        #expect(night.blue > night.red)
    }

    @Test func sunriseAndSunsetAreWarm() {
        let (rise, set) = DayCycle.sunTimes(on: at(12), calendar: calendar)
        let sunrise = DayCycle.light(at: at(Int(rise), Int(rise.truncatingRemainder(dividingBy: 1) * 60)), calendar: calendar)
        let sunset = DayCycle.light(at: at(Int(set), Int(set.truncatingRemainder(dividingBy: 1) * 60)), calendar: calendar)
        #expect(sunrise.red > 0.95 && sunrise.blue < 0.7)
        #expect(sunset.red > 0.95 && sunset.blue < 0.5 && sunset.green < 0.7)
    }

    @Test func theSunFollowsTheSeasons() {
        func day(_ month: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: 21, hour: 12))! }
        let winter = DayCycle.sunTimes(on: day(12), calendar: calendar), summer = DayCycle.sunTimes(on: day(6), calendar: calendar)
        #expect(winter.sunset - winter.sunrise < 10 && summer.sunset - summer.sunrise > 14)
        // South of the equator, the other way round
        var south = calendar
        south.timeZone = TimeZone(identifier: "Australia/Perth")!
        let southDecember = DayCycle.sunTimes(on: day(12), calendar: south)
        #expect(southDecember.sunset - southDecember.sunrise > 14)
    }

    @Test func lateNightWrapsToMidnight() {
        // Between the last point and midnight it stays night, ending exactly at midnight's light
        let late = DayCycle.light(at: at(23, 59), calendar: calendar), midnight = DayCycle.light(at: at(0), calendar: calendar)
        #expect(abs(late.blue - midnight.blue) < 0.01)
    }

    @Test func movesGradually() {
        // No jumps from one minute to the next
        var previous = DayCycle.light(at: at(0), calendar: calendar)
        for minute in stride(from: 1, to: 24 * 60, by: 1) {
            let light = DayCycle.light(at: at(minute / 60, minute % 60), calendar: calendar)
            #expect(abs(light.red - previous.red) < 0.02 && abs(light.blue - previous.blue) < 0.02)
            previous = light
        }
    }
}

/// The widget's light, laid over its background rather than multiplied
struct DayCycleOverlayTests {
    @Test func dayLaysNothingOver() {
        #expect(DayCycle.Light.day.overlay.opacity == 0)
    }

    @Test func whiteComesOutAsMultiplied() {
        // white × (1 − opacity) + colour × opacity = the light, channel by channel
        let night = DayCycle.night
        let (_, opacity) = night.overlay
        let channel = { (m: Double) in min(max((m - 1 + opacity) / opacity, 0), 1) }
        for m in [night.red, night.green, night.blue] {
            #expect(abs((1 - opacity) + channel(m) * opacity - m) < 0.0001)
        }
        #expect(opacity > 0.6)
    }
}
