import Foundation

/// One ghost running on its own dictionary engine, as a baseware (SSP) would run it: it loads the ghost, tells it
/// about the host, sends it events and turns its answers into scripts ready to play.
///
/// A ghost runs from boot to close, as on SSP: ghosts set themselves up in OnBoot, so taps, choices and random talk
/// boot it first (silently) if `boot()` wasn't called, and `close()` says OnClose before unloading, so the ghost
/// knows it was shut down properly. Unloading is when the engines write their save files, so always close (deinit
/// does if you forget).
///
/// Calls are synchronous and the host isn't thread-safe: use one host from one task at a time.
public final class ShioriHost {
    /// What the host tells the ghost about itself and its world
    public struct Environment: Sendable {
        /// Sent in `Sender:` and the `basewarename` NOTIFY
        public var basewareName = "UkagakaWidget"
        public var basewareVersion = "1.0"
        /// The user's name, sent with OnNotifyUserInfo and used for `%username` when the ghost doesn't keep its own
        /// (its `username` resource)
        public var userName = "user"
        /// Whether the user gave their name (`userName` isn't a stand-in): only then are a ghost's "what should I
        /// call you?" input boxes answered with it
        public var userNameKnown = true
        /// Whether the host answers input boxes itself (the widget, where nobody can type). The stage turns this off:
        /// boxes stay in the script, and the user's answer comes back through `answerInput` / `cancelInput`.
        public var answersInputBoxes = true
        /// With `answersInputBoxes`: boxes other than the user's name are left open rather than closed, and listed in
        /// `openBoxes`, for the app to ask the user later
        public var leavesInputBoxesOpen = false
        /// The user's birthday (year, month, day), sent with OnNotifyUserInfo
        public var userBirthday: DateComponents?
        /// Names of the installed ghosts (`installedghostname`), this one included
        public var installedGhosts: [String] = []
        /// The shell the ghost is wearing, sent with OnBoot
        public var shellName = "master"
        /// Waits this long for another process (the app or the widget) to finish with the ghost
        public var lockTimeout: Duration = .seconds(5)
        /// The ghost speaks English (its English edition): a name it keeps for the user in Japanese (its own default,
        /// such as ユーザーさん) gives way to `userName` in `%username`
        public var english = false
        /// The clock for `%` words; tests fix it
        public var now: @Sendable () -> Date = { Date() }

        public init() {}
    }

    public enum Failure: Error, Equatable {
        /// The folder isn't written for Kawari, Satori or YAYA
        case noEngine
        /// The engine refused to load the ghost
        case loadFailed
        /// Another process kept the ghost busy for longer than `lockTimeout`
        case busy
    }

    public let kind: ShioriKind
    /// The ghost's `ghost/master` folder
    public let directory: URL
    /// From descript.txt
    public let ghostName: String
    public let sakuraName: String
    public let keroName: String
    public private(set) var environment: Environment

    /// Most nested `\![raise]`/`\![embed]` followed for one script; a ghost that raises itself in a loop stops here
    public var maxRaiseDepth = 8

    private let engine: any ShioriEngine
    private var instance: Int?
    private var charset: ShioriCharset
    private var lock: FolderLock?
    private var userName: String?
    private var booted = false
    /// The input boxes answered while one script is followed: a box that's opened again is closed instead, so a
    /// ghost that asks again ("no, *your* name") doesn't loop
    private var answeredBoxes: Set<String> = []

    /// An input box a script opened: its kind (inputbox, dateinput, …), its id, and the text it starts with
    public struct InputBox: Sendable, Equatable {
        public let kind: String
        public let id: String
        public let text: String
        public init(kind: String, id: String, text: String = "") { self.kind = kind; self.id = id; self.text = text }
    }
    /// The boxes the last script left open (`Environment.leavesInputBoxesOpen`), for `answerInput` / `cancelInput` later
    public private(set) var openBoxes: [InputBox] = []
    private let started = ContinuousClock.now

    /// Loads the ghost in `directory` (its `ghost/master` folder) and sends it the host's information. `kind`
    /// defaults to the detected engine, and `engine` to the built-in one (tests pass a stand-in).
    public init(directory: URL, kind: ShioriKind? = nil, engine: (any ShioriEngine)? = nil,
                environment: Environment = Environment()) throws {
        guard let kind = kind ?? ShioriKind.detect(in: directory) else { throw Failure.noEngine }
        // Plugins the app has its own versions of, for the engines to find (SaoriBuiltins)
        SaoriBuiltins.installIfNeeded()
        // SSP keeps its own settings for each ghost in ghost/master/profile/, so ghosts count on the folder being
        // there: Taromati2 copies its database into it and tries again, without end, until the copy is found
        try? FileManager.default.createDirectory(at: directory.appendingPathComponent("profile"), withIntermediateDirectories: true)
        self.kind = kind
        self.directory = directory
        self.environment = environment
        self.engine = engine ?? NativeShioriEngine(kind)
        self.charset = kind.defaultCharset(in: directory)
        let descript = Descript(directory.appendingPathComponent("descript.txt"))
        ghostName = descript["name"] ?? directory.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        sakuraName = descript["sakura.name"] ?? ghostName
        keroName = descript["kero.name"] ?? ""

        guard let lock = FolderLock(directory, timeout: environment.lockTimeout) else { throw Failure.busy }
        self.lock = lock
        // A Kawari 7 ghost converted by an older version of the converter is converted again first (while it's ours)
        if kind == .kawari, Kawari7.needsConversion(directory) { _ = try? Kawari7.convert(directory) }
        guard let instance = SaoriBuiltins.calling(from: directory, { self.engine.load(ShioriKind.engineFolder(in: directory)) }) else { throw Failure.loadFailed }
        self.instance = instance
        sendHostInformation()
    }

    deinit { close() }

    /// Closes the ghost (OnClose, if it was booted), unloads it (it saves its variables) and lets other processes
    /// have it
    public func close() {
        if let instance {
            if booted { _ = send(ShioriRequest(id: "OnClose", references: ["user"])) }
            engine.unload(instance)
        }
        instance = nil
        lock = nil
    }

    // MARK: Requests

    /// Sends one request and reads the answer, as is: no commands followed, no words filled in
    public func send(_ request: ShioriRequest) -> ShioriResponse? {
        guard let instance, let data = SaoriBuiltins.calling(from: directory, {
                  engine.request(instance, request.encoded(charset: charset, sender: environment.basewareName)) }),
              let response = ShioriResponse(data, assuming: charset) else { return nil }
        // An engine that names its charset expects requests in it from then on
        if let declared = response["Charset"].flatMap(ShioriCharset.init(name:)) { charset = declared }
        return response
    }

    /// Tells the ghost something (a NOTIFY); its answer is ignored
    public func notify(_ id: String, _ references: [String] = []) {
        _ = send(ShioriRequest(.notify, id: id, references: references))
    }

    /// A value the ghost provides about itself (a resource: `username`, `sakura.recommendsites`, `version`, …)
    public func resource(_ id: String) -> String? {
        send(ShioriRequest(id: id))?.value
    }

    /// The ghost's script for an event, ready to play: `\![embed]` and `\![raise]` followed and `%` words filled in.
    /// Nil when it has nothing to say.
    public func script(for id: String, _ references: [String] = []) -> String? {
        var budget = maxRaiseDepth * 4
        answeredBoxes = []
        openBoxes = []
        let script = event(id, references, depth: 0, budget: &budget).map(expandWords)
        if let script, ScriptCommands.showsText(script) { lastSpoken = (id, references) }
        return script
    }

    /// The last event whose script shows something, with its references: what other ghosts are told it was
    /// answering (OnOtherGhostTalk)
    public private(set) var lastSpoken: (id: String, references: [String])?

    // MARK: Events

    /// The greeting for a fresh start: OnFirstBoot the very first time the ghost runs, otherwise OnBoot
    public func boot(firstTime: Bool = false) -> String? {
        boot(firstTime: firstTime, instead: nil)
    }

    /// The greeting when the ghost comes another way than a plain start, as SSP boots it: `instead` an event such as
    /// OnGhostChanged (switched to from another ghost), OnGhostCalled (called by one) or OnVanished (taking the place of
    /// one deleted), falling back to the usual greeting when the ghost doesn't answer it. The very first run is always
    /// OnFirstBoot.
    public func boot(firstTime: Bool, instead: (id: String, references: [String])?) -> String? {
        booted = true
        if !firstTime, let instead, let script = script(for: instead.id, instead.references), ScriptCommands.showsText(script) {
            return script
        }
        if firstTime, let script = script(for: "OnFirstBoot", ["0"]) { return script }
        return script(for: "OnBoot", [environment.shellName, "", "", "", "", "", "", ""])
    }

    /// Random talk: ticks the clock as a running baseware would (OnSecondChange each second, OnMinuteChange each
    /// minute, with "can talk" set) until the ghost says something. Answers that show nothing (a surface change) are
    /// played past. Stops after `maxSeconds` simulated seconds or `timeLimit` of real time, whichever is first.
    public func randomTalk(maxSeconds: Int = 3600, timeLimit: Duration = .seconds(2)) -> String? {
        bootSilently()
        let deadline = ContinuousClock.now + timeLimit
        let uptime = String(Int((ContinuousClock.now - started) / .seconds(3600)))
        // Reference0 uptime in hours, 1 off-screen, 2 overlapping, 3 can talk, 4 idle seconds
        let references = { (second: Int) in [uptime, "0", "0", "1", String(second)] }
        // YAYA's standard template (yaya_base) times talk by the real clock, which ticks can't move: ask for the
        // event its timer raises instead
        if kind == .yaya, let script = script(for: "OnAiTalk", references(0)), ScriptCommands.showsText(script) {
            return script
        }
        for second in 1...max(1, maxSeconds) {
            if let script = script(for: "OnSecondChange", references(second)), ScriptCommands.showsText(script) { return script }
            if second % 60 == 0, let script = script(for: "OnMinuteChange", references(second)),
               ScriptCommands.showsText(script) { return script }
            if ContinuousClock.now >= deadline { break }
        }
        return nil
    }

    /// The ghost's time signal for the hour that has just begun (OnHourTimeSignal, which SSP sends on the hour)
    public func timeSignal() -> String? {
        bootSilently()
        let uptime = String(Int((ContinuousClock.now - started) / .seconds(3600)))
        return script(for: "OnHourTimeSignal", [uptime, "0", "0", "1", "0"])
    }

    /// The user double-tapped a character (0 the main one, 1 the partner) on a part of its shell ("Head", "Face",
    /// "Bust", … from the shell's collision areas, or "" for no part). Falls back to a single click.
    public func tap(character: Int, part: String) -> String? {
        // Reference0/1 position, 2 wheel, 3 character, 4 part, 5 button (0 left), 6 device
        let references = ["0", "0", "0", String(character), part, "0", "touch"]
        bootSilently()
        return script(for: "OnMouseDoubleClick", references) ?? script(for: "OnMouseClick", references)
    }

    /// The user picked a choice (`\q[title,id,...]`). An id that names an event ("On…") is sent as that event with the
    /// choice's extra arguments; any other id goes to OnChoiceSelectEx, then OnChoiceSelect.
    public func choose(title: String, id: String, arguments: [String] = []) -> String? {
        bootSilently()
        if id.hasPrefix("On") { return script(for: id, arguments) }
        return script(for: "OnChoiceSelectEx", [title, id] + arguments) ?? script(for: "OnChoiceSelect", [id] + arguments)
    }

    /// The user tapped an anchor (`\_a[id,...]text\_a`). An id that names an event ("On…") is sent as that event;
    /// any other goes to OnAnchorSelectEx (Reference0 the text, 1 the id), then OnAnchorSelect (Reference0 the id).
    public func anchor(text: String, id: String, arguments: [String] = []) -> String? {
        bootSilently()
        if id.hasPrefix("On") { return script(for: id, arguments) }
        return script(for: "OnAnchorSelectEx", [text, id] + arguments) ?? script(for: "OnAnchorSelect", [id] + arguments)
    }

    // MARK: Running live (the app's stage)

    private var seconds = 0

    /// One second of a running baseware: OnSecondChange (Reference3 "can talk" when nothing is playing, Reference4
    /// the seconds since the user last did something), and OnMinuteChange every 60th. Returns a script that shows
    /// something, if the ghost has one.
    public func secondChange(canTalk: Bool, idleSeconds: Int) -> String? {
        bootSilently()
        seconds += 1
        let uptime = String(Int((ContinuousClock.now - started) / .seconds(3600)))
        let references = [uptime, "0", "0", canTalk ? "1" : "0", String(idleSeconds)]
        if let script = script(for: "OnSecondChange", references), ScriptCommands.showsText(script) { return script }
        if seconds % 60 == 0, let script = script(for: "OnMinuteChange", references), ScriptCommands.showsText(script) { return script }
        return nil
    }

    /// A single click on a character with a mouse button (0 left, 1 right, 2 middle): OnMouseClick. A right click
    /// that the ghost doesn't answer is where a baseware shows its own menu.
    public func click(character: Int, part: String, button: Int) -> String? {
        bootSilently()
        return script(for: "OnMouseClick", ["0", "0", "0", String(character), part, String(button), "touch"])
    }

    /// The user typed something to the ghost (SSP's communicate box): OnCommunicate, Reference0 "user", 1 the text
    public func communicate(_ text: String) -> String? {
        bootSilently()
        return script(for: "OnCommunicate", ["user", text])
    }

    /// The user stroked a character's part (OnMouseMove, as a mouse moving over it); petting in Satori ghosts
    public func stroke(character: Int, part: String) -> String? {
        bootSilently()
        return script(for: "OnMouseMove", ["0", "0", "0", String(character), part, "0", "touch"])
    }

    /// The user answered an input box the script opened: an id starting with "On" is that event with the text in
    /// Reference0, any other goes to OnUserInput (Reference0 the id, 1 the text)
    public func answerInput(id: String, text: String) -> String? {
        bootSilently()
        if id.hasPrefix("On") { return script(for: id, [text]) }
        return script(for: "OnUserInput", [id, text])
    }

    /// The user closed an input box without answering
    public func cancelInput(id: String) -> String? {
        bootSilently()
        return script(for: "OnUserInputCancel", [id, "close"])
    }

    /// OnClose's script, for a baseware that shows the goodbye; `close()` then unloads without sending it again
    public func goodbye() -> String? {
        guard booted else { return nil }
        booted = false
        return script(for: "OnClose", ["user"])
    }

    /// Boots the ghost without showing its greeting, if it hasn't booted
    private func bootSilently() {
        if !booted { _ = boot() }
    }

    // MARK: Following commands

    /// The script for an event with its `\![embed]`, `\![raise]` and `\![notify]` commands carried out. Raises are
    /// followed the way SSP plays them: a raised event that answers interrupts the rest of the script.
    private func event(_ id: String, _ references: [String], depth: Int, budget: inout Int) -> String? {
        guard budget > 0 else { return nil }
        budget -= 1
        guard let raw = send(ShioriRequest(id: id, references: references))?.value else { return nil }
        // As SSP does, every script goes through the ghost's OnTranslate before it's played (a ghost that doesn't
        // handle it answers nothing, and the script stays as it is)
        let script = id == "OnTranslate" ? raw : (send(ShioriRequest(id: "OnTranslate", references: [raw]))?.value).flatMap { $0.isEmpty ? nil : $0 } ?? raw
        guard depth < maxRaiseDepth else { return script }
        var output = ""
        var rest = script
        var boxes: [InputBox] = []
        while let command = ScriptCommands.commands(in: rest).first {
            output += rest[..<command.range.lowerBound]
            let arguments = Array(command.arguments.dropFirst())
            let follow = { (budget: inout Int) in
                arguments.first.flatMap { self.event($0, Array(arguments.dropFirst()), depth: depth + 1, budget: &budget) }
            }
            switch command.name {
            case "embed":
                output += follow(&budget) ?? ""
            case "raise":
                if let raised = follow(&budget) { return output + raised }
            case "notify":
                if let id = arguments.first { notify(id, Array(arguments.dropFirst())) }
            case "open" where environment.answersInputBoxes && Self.isInputBox(arguments.first) && arguments.count > 1:
                // Nobody can type in the widget: the box is answered after the script as soon as it's shown
                let text = arguments.first { $0.hasPrefix("--text=") }.map { String($0.dropFirst("--text=".count)) }
                    ?? (arguments.count > 3 && !arguments[3].hasPrefix("--") ? arguments[3] : "")
                boxes.append(InputBox(kind: arguments[0].lowercased(), id: arguments[1], text: text))
            default:
                output += rest[command.range]
            }
            rest = String(rest[command.range.upperBound...])
        }
        output += rest
        for box in boxes {
            guard let answer = answer(box, depth: depth, budget: &budget) else { continue }
            // The script usually ends (\e) right after opening the box: the answer plays on after it
            if let end = output.range(of: "\\\\e\\s*$", options: .regularExpression) { output.removeSubrange(end) }
            output += answer
        }
        return output.isEmpty ? nil : output
    }

    // MARK: Input boxes

    /// `\![open,inputbox,…]` and the other input boxes (`passwordinput`, `dateinput`, `sliderinput`, …)
    static func isInputBox(_ kind: String?) -> Bool {
        guard let kind = kind?.lowercased() else { return false }
        return kind == "inputbox" || kind.hasSuffix("input")
    }

    /// Whether an input box asks what to call the user (OnNameTeach, OnInputUserName, OnSoraName, …). Boxes for
    /// other names (a task's, a ghost's) aren't.
    func asksUserName(_ id: String) -> Bool {
        let id = id.lowercased()
        let own = "on" + sakuraName.lowercased().filter { !$0.isWhitespace } + "name"
        return ["nameteach", "teachname", "username", "changename", "callname", "yourname"].contains { id.contains($0) }
            || id == own
    }

    /// The ghost's answer to one of its input boxes, as SSP sends it. A box asking the user's name is answered with
    /// the name the user gave (an id starting with "On" is that event with Reference0 the text, otherwise
    /// OnUserInput with Reference0 the id and Reference1 the text). Any other box is closed (OnUserInputCancel,
    /// Reference1 "close"), as if the user had dismissed it, unless `leavesInputBoxesOpen`.
    private func answer(_ box: InputBox, depth: Int, budget: inout Int) -> String? {
        guard depth < maxRaiseDepth else { return nil }
        if box.kind == "inputbox", environment.userNameKnown, asksUserName(box.id), !answeredBoxes.contains(box.id) {
            answeredBoxes.insert(box.id)
            let name = environment.userName
            if box.id.hasPrefix("On") { return event(box.id, [name], depth: depth + 1, budget: &budget) }
            return event("OnUserInput", [box.id, name], depth: depth + 1, budget: &budget)
        }
        if environment.leavesInputBoxesOpen {
            if !openBoxes.contains(box) { openBoxes.append(box) }
            return nil
        }
        return event("OnUserInputCancel", [box.id, "close"], depth: depth + 1, budget: &budget)
    }

    /// `%username`, `%selfname` and the other words a baseware fills in
    private func expandWords(_ script: String) -> String {
        guard script.contains("%") else { return script }
        let script = expandProperties(script)
        if userName == nil {
            let own = resource("username")
            let japanese = own?.range(of: "[\\p{Hiragana}\\p{Katakana}\\p{Han}]", options: .regularExpression) != nil
            userName = environment.english && japanese ? environment.userName : own ?? environment.userName
        }
        let now = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: environment.now())
        return ScriptCommands.expandWords(in: script, [
            ("username", userName ?? environment.userName),
            ("selfname2", sakuraName), ("selfname", sakuraName), ("keroname", keroName),
            ("year", String(now.year ?? 0)), ("month", String(now.month ?? 0)), ("day", String(now.day ?? 0)),
            ("hour", String(now.hour ?? 0)), ("minute", String(now.minute ?? 0)), ("second", String(now.second ?? 0)),
        ])
    }

    /// `%property[…]`, SSP's properties, for those a ghost here can have: the baseware, this ghost and its shell, the
    /// time. Others are empty, as SSP leaves an unknown property.
    func expandProperties(_ script: String) -> String {
        guard script.contains("%property[") else { return script }
        let now = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: environment.now())
        let values: [String: String] = [
            "baseware.name": environment.basewareName, "baseware.version": environment.basewareVersion,
            "currentghost.name": ghostName, "currentghost.sakuraname": sakuraName, "currentghost.keroname": keroName,
            "currentghost.shelllist.current.name": environment.shellName, "currentghost.shell.name": environment.shellName,
            "system.year": String(now.year ?? 0), "system.month": String(now.month ?? 0), "system.day": String(now.day ?? 0),
            "system.hour": String(now.hour ?? 0), "system.minute": String(now.minute ?? 0), "system.second": String(now.second ?? 0),
            "system.dayofweek": String((now.weekday ?? 1) - 1),
            "system.millisecond": String(Calendar.current.component(.nanosecond, from: environment.now()) / 1_000_000),
            // The device: its system, processors and memory (KB, as SSP gives it)
            "system.os.type": Self.osName, "system.os.name": Self.osName, "system.os.version": Self.osVersion,
            "system.cpu.num": String(ProcessInfo.processInfo.activeProcessorCount),
            "system.memory.phyt": String(ProcessInfo.processInfo.physicalMemory / 1024),
        ]
        let ns = script as NSString
        var out = ""
        var last = 0
        for m in Self.propertyRegex.matches(in: script, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += values[ns.substring(with: m.range(at: 1)).lowercased()] ?? ""
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }
    private static let propertyRegex = try! NSRegularExpression(pattern: "%property\\[([^\\]]*)\\]")
    private static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
    #if os(iOS)
    private static let osName = "iOS"
    #else
    private static let osName = "macOS"
    #endif

    // MARK: Host information

    /// The NOTIFYs SSP sends after loading a ghost: who the baseware is and what's installed. Lists are separated by
    /// byte 1, as SSP does.
    private func sendHostInformation() {
        notify("basewarename", [environment.basewareName])
        notify("basewareversion", [environment.basewareVersion, environment.basewareName])
        notify("ownerghostname", [ghostName])
        let installed = environment.installedGhosts.isEmpty ? [ghostName] : environment.installedGhosts
        notify("installedghostname", [installed.joined(separator: "\u{1}")])
        notify("OnNotifySelfInfo", [ghostName, sakuraName, keroName, environment.shellName, ""])
        // Reference0 nickname, 1 full name, 2 birthday "year,month,day", 3 sex (left unsaid). SSP always has the whole
        // date; the app asks only the month and day, so without a year nothing is said (Taromati2 took "0,10,13" for
        // a birthday and asked to sync it)
        let birthday = environment.userBirthday.flatMap { date in
            date.year.flatMap { year in date.month.flatMap { month in date.day.map { "\(year),\(month),\($0)" } } }
        } ?? ""
        notify("OnNotifyUserInfo", [environment.userName, environment.userName, birthday, ""])
    }
}

/// descript.txt: `key,value` lines, in the charset its `charset,` line names (else UTF-8, else Shift_JIS)
struct Descript {
    private var values: [String: String] = [:]

    init(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let latin = String(data: data, encoding: .isoLatin1) ?? ""
        let declared = latin.components(separatedBy: .newlines).first { $0.lowercased().hasPrefix("charset,") }
            .flatMap { ShioriCharset(name: $0.dropFirst("charset,".count).trimmingCharacters(in: .whitespaces)) }
        guard let text = declared.flatMap({ String(data: data, encoding: $0.encoding) })
                ?? String(data: data, encoding: .utf8) ?? String(data: data, encoding: ShioriCharset.shiftJIS.encoding) else { return }
        for line in text.components(separatedBy: .newlines) {
            guard let comma = line.firstIndex(of: ","), !line.hasPrefix("//") else { continue }
            let key = line[..<comma].trimmingCharacters(in: .whitespaces).lowercased()
            if values[key] == nil { values[key] = line[line.index(after: comma)...].trimmingCharacters(in: .whitespaces) }
        }
    }

    subscript(key: String) -> String? { values[key].flatMap { $0.isEmpty ? nil : $0 } }
}

/// An exclusive lock on a ghost's folder, held while its engine is loaded, so the app and the widget never run the
/// same ghost (and write its save files) at once. Released when the lock goes away.
final class FolderLock {
    private let fd: Int32

    init?(_ directory: URL, timeout: Duration) {
        fd = open(directory.appendingPathComponent(".engine.lock").path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return nil }
        let deadline = ContinuousClock.now + timeout
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard ContinuousClock.now < deadline else { Darwin.close(fd); return nil }
            usleep(50_000)
        }
    }

    deinit {
        flock(fd, LOCK_UN)
        Darwin.close(fd)
    }
}
