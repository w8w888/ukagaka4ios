import Foundation
import ShioriEngines

/// An installed ghost running on its own engine (Kawari, Satori or YAYA, through ShioriHost) for one round of the
/// widget: the engine is loaded on first use, asked for the round's lines, and closed (the ghost saves) at the end.
/// Its answers come back as lines the widget plays like any other (SakuraScript.conversation). Always `close()` it.
///
/// A ghost runs on its engine when its engine files were kept at import (Ghosts/<ghost>/master), the engine hasn't
/// crashed on it, and the user hasn't turned its engine off (`offKey`). A translated ghost shown in English has its
/// engine's lines put together from the translation cache (EngineTranslation).
///
/// Crash guard: C++ crashes can't be caught, so a "running" mark holding the process id is set while the engine is
/// loaded. If a later run finds a mark left by another process, that process died with the engine loaded, and the
/// ghost goes back to its converted lines (`crashedKey`) until the app turns its engine on again.
final class GhostEngineSession {
    let ghost: String
    private let defaults: UserDefaults?
    private let groupURL: URL?
    private let lockTimeout: Duration
    private var translation: EngineTranslation?
    private var host: ShioriHost?
    private var opened = false

    /// The ghost's engine files: its ghost/master folder, kept at import; with English applied, its English edition's
    /// (`englishFolder`) when it has one
    static func folder(for ghost: String, groupURL: URL? = GhostFactory.containerURL,
                       language: String = GhostDictionary.dialogueLanguage) -> URL? {
        guard let base = groupURL?.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))") else { return nil }
        let english = base.appendingPathComponent(englishFolder)
        if language == "en", FileManager.default.fileExists(atPath: english.path) { return english }
        let dir = base.appendingPathComponent("master")
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }

    // MARK: English editions

    /// A ghost's English edition (`english/` in its package, beside `ghost/`): its ghost/master files translated by
    /// hand, so the ghost speaks English as its translator wrote it rather than through the translation cache. The
    /// engine runs these files from `englishFolder` when English is applied; `editionFile` (english.txt) is kept in
    /// the ghost's folder, and marks it.
    static let englishFolder = "master.en"
    static let editionFile = "english.txt"

    /// Whether the ghost has an English edition
    static func hasEnglishEdition(_ ghost: String, groupURL: URL? = GhostFactory.containerURL) -> Bool {
        guard let g = groupURL else { return false }
        return FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/\(editionFile)").path)
    }

    /// english.txt's `key,value` lines: `shared,<file>` (one per file the two editions keep in one place: what the
    /// ghost saves, so it remembers the same things in both languages), `translator,<name>`, `version,<n>`
    static func editionInfo(_ text: String) -> (shared: [String], translator: String?, version: String?) {
        var shared = [String](), translator: String?, version: String?
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            switch parts[0].lowercased() {
            case "shared": shared.append(parts[1].replacingOccurrences(of: "\\", with: "/"))
            case "translator": translator = parts[1]
            case "version": version = parts[1]
            default: break
            }
        }
        return (shared, translator, version)
    }

    /// Keeps an English edition's engine files: `master` (the package's ghost/master with the translated files laid over
    /// it) as `englishFolder`, its `shared` files linked to the original's (installed first), converted as the original
    /// is (a Kawari 7 ghost to Kawari 8)
    static func installEnglish(from master: URL, ghost: String, shared: [String], groupURL: URL? = GhostFactory.containerURL) throws {
        guard let groupURL, ShioriKind.detect(in: master) != nil else { return }
        let fm = FileManager.default
        let base = groupURL.appendingPathComponent("Ghosts/\(ghost)")
        let destination = base.appendingPathComponent(englishFolder)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.copyItem(at: master, to: destination)
        for name in shared {
            let file = destination.appendingPathComponent(name)
            guard fm.fileExists(atPath: base.appendingPathComponent("master/\(name)").path) else { continue }
            try? fm.removeItem(at: file)
            // Relative, so it holds wherever the App Group's folder is
            let depth = name.split(separator: "/").count
            try fm.createSymbolicLink(atPath: file.path, withDestinationPath: String(repeating: "../", count: depth) + "master/" + name)
        }
        if Kawari7.needsConversion(destination) { try Kawari7.convert(destination) }
    }

    /// Keeps a package's ghost/master folder as the ghost's engine files, if it's written for one of our engines.
    /// A Kawari 7 ghost (kawari.ini, no kawarirc.kis) is converted to run on Kawari 8 (`Kawari7`). Returns the engine,
    /// or nil when the ghost stays on its imported lines.
    @discardableResult
    static func install(from packageRoot: URL, ghost: String, groupURL: URL? = GhostFactory.containerURL,
                        defaults: UserDefaults? = GhostFactory.sharedDefaults) throws -> String? {
        let fm = FileManager.default
        func child(_ dir: URL, _ name: String) -> URL? {
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).first { $0.lastPathComponent.lowercased() == name }
        }
        guard let master = child(packageRoot, "ghost").flatMap({ child($0, "master") }),
              let kind = ShioriKind.detect(in: master), let groupURL else { return nil }
        let destination = groupURL.appendingPathComponent("Ghosts/\(ghost)/master")
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: master, to: destination)
        if Kawari7.needsConversion(destination) { try Kawari7.convert(destination) }
        // A fresh install gets a fresh start, even if the engine crashed on an earlier copy
        defaults?.removeObject(forKey: crashedKey(ghost))
        defaults?.removeObject(forKey: quietKey(ghost))
        return kind.rawValue
    }

    /// Set (to true) once the engine has crashed on this ghost
    static func crashedKey(_ ghost: String) -> String { "engineCrashed.\(GhostFactory.normalize(ghost))" }
    /// Set to the process id while the engine is loaded for this ghost
    static func runningKey(_ ghost: String) -> String { "engineRunning.\(GhostFactory.normalize(ghost))" }
    /// Set (to true) when the user has turned the ghost's engine off in the app
    static func offKey(_ ghost: String) -> String { "engineOff.\(GhostFactory.normalize(ghost))" }

    // MARK: The stage's lease (Stage_Plan.md S2)

    /// Until when the app's stage has the ghost (renewed every few seconds while it's open). While it does, the widget
    /// doesn't load the ghost's engine: it holds what it shows and starts fresh once the stage lets go.
    static func leaseKey(_ ghost: String) -> String { "stageLease.\(GhostFactory.normalize(ghost))" }

    /// When the stage's lease on the ghost runs out, if it holds one now
    static func leaseExpiry(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, now: Date = Date()) -> Date? {
        guard let until = defaults?.object(forKey: leaseKey(ghost)) as? Date, until > now else { return nil }
        return until
    }

    /// Sets (or with nil, gives up) the stage's lease
    static func setLease(_ ghost: String, until: Date?, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        if let until { defaults?.set(until, forKey: leaseKey(ghost)) } else { defaults?.removeObject(forKey: leaseKey(ghost)) }
    }

    // MARK: The stage feeding the widget (Stage_Plan.md S2b)

    /// What the ghost last said on the stage, for a widget showing it meanwhile (beside the app, on iPad)
    static func stageLineKey(_ ghost: String) -> String { "stageLine.\(GhostFactory.normalize(ghost))" }
    static func stageLineDateKey(_ ghost: String) -> String { "stageLineDate.\(GhostFactory.normalize(ghost))" }

    /// Keeps (or with nil, forgets) the line the stage just played. Its choices are left out: they're answered on the
    /// stage.
    static func setStageLine(_ line: GhostConversation?, ghost: String, at date: Date = Date(), defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        guard var line else {
            defaults?.removeObject(forKey: stageLineKey(ghost))
            defaults?.removeObject(forKey: stageLineDateKey(ghost))
            return
        }
        line.choices = nil
        guard let data = try? JSONEncoder().encode(line) else { return }
        defaults?.set(data, forKey: stageLineKey(ghost))
        defaults?.set(date, forKey: stageLineDateKey(ghost))
    }

    static func stageLine(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> (line: GhostConversation, date: Date)? {
        guard let data = defaults?.data(forKey: stageLineKey(ghost)), let date = defaults?.object(forKey: stageLineDateKey(ghost)) as? Date,
              let line = try? JSONDecoder().decode(GhostConversation.self, from: data) else { return nil }
        return (line, date)
    }

    /// The name of the engine the ghost's kept files are written for ("Kawari", "Satori", "YAYA"), or nil if it has none
    static func engineName(for ghost: String, groupURL: URL? = GhostFactory.containerURL) -> String? {
        guard let folder = folder(for: ghost, groupURL: groupURL), let kind = ShioriKind.detect(in: folder) else { return nil }
        switch kind {
        case .kawari: return "Kawari"
        case .satori: return "Satori"
        case .yaya: return "YAYA"
        }
    }

    /// Whether this ghost's rounds come from its engine. Also notices a crash on the last run (see above).
    static func isActive(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults,
                         groupURL: URL? = GhostFactory.containerURL) -> Bool {
        guard let folder = folder(for: ghost, groupURL: groupURL), ShioriKind.detect(in: folder) != nil else { return false }
        if let pid = defaults?.object(forKey: runningKey(ghost)) as? Int, pid != Int(getpid()) {
            defaults?.set(true, forKey: crashedKey(ghost))
            defaults?.removeObject(forKey: runningKey(ghost))
        }
        return !(defaults?.bool(forKey: crashedKey(ghost)) ?? false) && !(defaults?.bool(forKey: offKey(ghost)) ?? false)
    }

    /// - Parameter lockTimeout: how long to wait while the other process (app or widget) has the ghost loaded
    init(ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, groupURL: URL? = GhostFactory.containerURL,
         lockTimeout: Duration = .seconds(5)) {
        self.ghost = GhostFactory.normalize(ghost)
        self.defaults = defaults
        self.groupURL = groupURL
        self.lockTimeout = lockTimeout
        // Shown in English: only a ghost that has been translated (the rest show what they say, as they do now)
        if let g = groupURL, FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(self.ghost)/dialogues.en.json").path) {
            // An English edition speaks English itself
            translation = Self.hasEnglishEdition(self.ghost, groupURL: g) ? nil : EngineTranslation(ghost: self.ghost, groupURL: g)
        }
    }

    /// The loaded ghost, loading it the first time. Nil if it can't be loaded (the round then uses converted lines).
    private func open() -> ShioriHost? {
        if opened { return host }
        opened = true
        guard let folder = Self.folder(for: ghost, groupURL: groupURL) else { return nil }
        var environment = Self.environment(for: ghost, defaults: defaults, groupURL: groupURL)
        environment.lockTimeout = lockTimeout
        // Nobody can type in the widget: a question other than the user's name waits for the app (`PendingInput`)
        environment.leavesInputBoxesOpen = true
        defaults?.set(Int(getpid()), forKey: Self.runningKey(ghost))
        host = try? ShioriHost(directory: folder, environment: environment)
        if host == nil { defaults?.removeObject(forKey: Self.runningKey(ghost)) }
        return host
    }

    /// What the host tells the ghost: the user's name and birthday, the installed ghosts, its shell. Shared with
    /// the stage's engine.
    static func environment(for ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults,
                            groupURL: URL? = GhostFactory.containerURL) -> ShioriHost.Environment {
        let ghost = GhostFactory.normalize(ghost)
        var environment = ShioriHost.Environment()
        let name = GhostDictionary.userName(ghostName: ghost, groupURL: groupURL)
        environment.userName = name.isEmpty ? GhostDictionary.defaultUserName : name
        environment.userNameKnown = !name.isEmpty
        let month = defaults?.integer(forKey: "userBirthdayMonth") ?? 0, day = defaults?.integer(forKey: "userBirthdayDay") ?? 0
        if month > 0, day > 0 { environment.userBirthday = DateComponents(month: month, day: day) }
        environment.installedGhosts = GhostFactory.installedGhostNames()
        environment.shellName = (defaults?.dictionary(forKey: "ghostShellMap") as? [String: String])?[ghost] ?? "master"
        environment.english = GhostDictionary.dialogueLanguage == "en" && hasEnglishEdition(ghost, groupURL: groupURL)
        return environment
    }

    /// Closes the ghost (it saves) and clears the running mark
    func close() {
        translation?.savePending()
        translation = nil
        guard let host else { return }
        host.close()
        self.host = nil
        defaults?.removeObject(forKey: Self.runningKey(ghost))
    }

    // MARK: Lines

    /// The greeting for a fresh round: the ghost's first-ever boot, or an ordinary one
    func greeting(firstTime: Bool) -> GhostConversation? { line(open()?.boot(firstTime: firstTime)) }

    /// How long a ghost that had no random talk isn't asked again: asking costs up to a second of the widget's
    /// time, and some ghosts never talk on their own (a game, a template with no talk yet)
    static let quietPause: TimeInterval = 15 * 60

    /// Until when the ghost isn't asked for random talk (see `quietPause`)
    static func quietKey(_ ghost: String) -> String { "engineQuietUntil.\(GhostFactory.normalize(ghost))" }

    /// A random talk. Nil also while the ghost is resting after having none (`quietPause`).
    func talk(now: Date = Date()) -> GhostConversation? {
        if let until = defaults?.object(forKey: Self.quietKey(ghost)) as? Date, until > now { return nil }
        guard let host = open() else { return nil }
        guard let script = host.randomTalk(timeLimit: .seconds(1)) else {
            defaults?.set(now.addingTimeInterval(Self.quietPause), forKey: Self.quietKey(ghost))
            return nil
        }
        return line(script)
    }

    /// The reaction to a tap, stored by TouchIntent as "character.Part" or "character"
    func reaction(to touch: String) -> GhostConversation? {
        let parts = touch.split(separator: ".", maxSplits: 1).map(String.init)
        guard let character = parts.first.flatMap(Int.init) else { return nil }
        return line(open()?.tap(character: character, part: parts.count > 1 ? parts[1] : ""))
    }

    /// What a choice from one of the engine's lines leads to (its id as SakuraScript.engineChoice made it)
    func answer(_ choiceID: String) -> GhostConversation? {
        // A choice can change whether the ghost talks (a talk-rate menu): ask again from now on
        defaults?.removeObject(forKey: Self.quietKey(ghost))
        // An anchor's words (\_a) go to OnAnchorSelect rather than OnChoiceSelect
        // An answer the app collected for one of the ghost's questions (`PendingInput.answerID`)
        if choiceID.hasPrefix(PendingInput.answerPrefix) {
            let parts = choiceID.dropFirst(PendingInput.answerPrefix.count).components(separatedBy: SakuraScript.choiceSeparator)
            guard parts.count >= 3 else { return nil }
            if parts[0] == "1" { return line(open()?.answerInput(id: parts[1], text: parts[2...].joined(separator: SakuraScript.choiceSeparator))) }
            return line(open()?.cancelInput(id: parts[1]))
        }
        let isAnchor = choiceID.hasPrefix(SakuraScript.anchorPrefix)
        let parts = choiceID.dropFirst(isAnchor ? 1 : 0).components(separatedBy: SakuraScript.choiceSeparator)
        guard parts.count >= 2 else { return nil }
        if isAnchor { return line(open()?.anchor(text: parts[0], id: parts[1], arguments: Array(parts.dropFirst(2)))) }
        // \q[label,script:...] is a script to play, not an event
        if parts[1].hasPrefix("script:") { return line(String(parts[1].dropFirst(7))) }
        return line(open()?.choose(title: parts[0], id: parts[1], arguments: Array(parts.dropFirst(2))))
    }

    /// What the ghost says when its choices went unanswered for their timeout (OnChoiceTimeout), if anything
    func choiceTimedOut() -> GhostConversation? { line(open()?.script(for: "OnChoiceTimeout", [""])) }

    /// The time signal for the hour, if the ghost has one
    func timeSignal() -> GhostConversation? { line(open()?.timeSignal()) }

    // MARK: Timers

    /// An event a script asked for later (\![timerraise,ms,repeat,event,…]), raised in a later round
    struct Timer: Codable, Equatable {
        var due: Date
        var every: TimeInterval
        var left: Int
        var event: String
        var references: [String]
    }

    static func timersKey(_ ghost: String) -> String { "engineTimers.\(GhostFactory.normalize(ghost))" }
    /// The widget can't look again much sooner than this, and won't repeat a timer more than `mostRepeats` times
    static let shortestTimer: TimeInterval = 60
    static let mostRepeats = 10

    static func timers(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> [Timer] {
        (defaults?.data(forKey: timersKey(ghost))).flatMap { try? JSONDecoder().decode([Timer].self, from: $0) } ?? []
    }

    private static func save(_ timers: [Timer], _ ghost: String, defaults: UserDefaults?) {
        if timers.isEmpty { defaults?.removeObject(forKey: timersKey(ghost)) }
        else if let data = try? JSONEncoder().encode(timers) { defaults?.set(data, forKey: timersKey(ghost)) }
    }

    /// When the next timer is due, if any
    static func nextTimer(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Date? {
        timers(ghost, defaults: defaults).map(\.due).min()
    }

    /// Notes the timers a script sets: a delay of 0 stops the event's timer, a repeat of 0 (forever) is `mostRepeats`
    static func noteTimers(in script: String, ghost: String, defaults: UserDefaults?, now: Date = Date()) {
        let ns = script as NSString
        let found = timerRegex.matches(in: script, range: NSRange(location: 0, length: ns.length))
        guard !found.isEmpty else { return }
        var timers = timers(ghost, defaults: defaults)
        for m in found {
            let f = ns.substring(with: m.range(at: 1)).split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
            guard f.count >= 3, let ms = Double(f[0]), !f[2].isEmpty else { continue }
            timers.removeAll { $0.event == f[2] }
            guard ms > 0 else { continue }
            let every = max(ms / 1000, shortestTimer)
            let repeats = Int(f[1]) ?? 1
            timers.append(Timer(due: now.addingTimeInterval(every), every: every, left: repeats <= 0 ? mostRepeats : min(repeats, mostRepeats),
                                event: f[2], references: Array(f.dropFirst(3))))
        }
        save(timers, ghost, defaults: defaults)
    }
    private static let timerRegex = try! NSRegularExpression(pattern: "\\\\!\\[timerraise,([^\\]]*)\\]", options: [.caseInsensitive])

    /// The earliest timer that's due, raised: what the ghost says to it (the timer then waits for its next repeat)
    func raiseDueTimer(now: Date = Date()) -> GhostConversation? {
        var timers = Self.timers(ghost, defaults: defaults)
        guard let i = timers.indices.filter({ timers[$0].due <= now }).min(by: { timers[$0].due < timers[$1].due }) else { return nil }
        let timer = timers[i]
        timers[i].left -= 1
        timers[i].due = now.addingTimeInterval(timer.every)
        if timers[i].left <= 0 { timers.remove(at: i) }
        Self.save(timers, ghost, defaults: defaults)
        return line(open()?.script(for: timer.event, timer.references))
    }

    // MARK: Changes

    /// A change of shell or ghost a script asked for (\![change,shell,…], \![change,ghost,…]), carried out when the
    /// widget's next round starts: ["shell": name] and/or ["ghost": name]
    static func changeKey(_ ghost: String) -> String { "engineChange.\(GhostFactory.normalize(ghost))" }

    static func noteChanges(in script: String, ghost: String, defaults: UserDefaults?) {
        let ns = script as NSString
        var change = defaults?.dictionary(forKey: changeKey(ghost)) as? [String: String] ?? [:]
        for m in changeRegex.matches(in: script, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            if !name.isEmpty { change[ns.substring(with: m.range(at: 1)).lowercased()] = name }
        }
        if !change.isEmpty { defaults?.set(change, forKey: changeKey(ghost)) }
    }
    private static let changeRegex = try! NSRegularExpression(pattern: "\\\\!\\[change,(shell|ghost),([^\\],]*)", options: [.caseInsensitive])

    /// A script as a line, or nil if it shows nothing
    private func line(_ script: String?) -> GhostConversation? {
        guard let script else { return nil }
        Self.noteTimers(in: script, ghost: ghost, defaults: defaults)
        Self.noteChanges(in: script, ghost: ghost, defaults: defaults)
        var line = SakuraScript.conversation(SakuraScript.prepareEngineScript(script), keepChoiceArguments: true)
        // A question left open: kept for the app to ask, and the widget says so
        if let box = host?.openBoxes.last {
            let question = line.orderedTurns.map {
                FontStyle.plain(SakuraScript.balloon(in: $0.text).text)
                    .replacingOccurrences(of: "\\[(?:SURF|SET|CALC|WAIT|GAP):[^\\]]*\\]|\\[PAGE\\]", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }.joined(separator: "\n")
            PendingInput.save(PendingInput(ghost: ghost, kind: box.kind, boxID: box.id, text: box.text, question: question, date: Date()), defaults: defaults)
            var turns = line.orderedTurns
            turns.append(GhostTurn(character: 0, text: "\n[FONT:height,-2][FONT:color,#8E8E93]\(PendingInput.hint)"))
            var asked = GhostConversation(turns: turns, charA_surface: line.charA_surface, charB_surface: line.charB_surface, choices: line.choices)
            asked.choiceTimeout = line.choiceTimeout
            line = asked
        }
        let shows = !SakuraScript.visibleText(line.charA_text + line.charB_text).isEmpty
        guard shows || line.choices != nil else { return nil }
        // In English: nil until every piece is translated (the widget then plays a translated converted line)
        if translation != nil { return translation?.english(line) }
        return line
    }
}

/// A question a ghost asked in the widget (an input box other than the user's name), waiting for the app to ask it
/// the next time it's open. The answer goes back through the widget's next reload, as a tapped choice does
/// (`answerID`), or straight to the ghost when it's on the stage. One per ghost, the latest; dropped after `lifetime`.
struct PendingInput: Codable, Equatable, Identifiable {
    var ghost: String
    /// inputbox, passwordinput, dateinput, timeinput, sliderinput, …
    var kind: String
    var boxID: String
    /// What the box starts with
    var text: String
    /// What the ghost said when it asked
    var question: String
    var date: Date
    var id: String { ghost }

    static let key = "pendingInputs"
    static let lifetime: TimeInterval = 3 * 24 * 3600
    static let hint = "(Open the app to answer.)"
    /// Starts a choice id that carries an answer: "1" or "0" (closed), the box's id, the text
    static let answerPrefix = "\u{4}"

    static func all(defaults: UserDefaults? = GhostFactory.sharedDefaults, now: Date = Date()) -> [PendingInput] {
        let saved = (defaults?.data(forKey: key)).flatMap { try? JSONDecoder().decode([PendingInput].self, from: $0) } ?? []
        return saved.filter { now.timeIntervalSince($0.date) < lifetime }
    }

    static func save(_ input: PendingInput, defaults: UserDefaults?) {
        var saved = all(defaults: defaults).filter { $0.ghost != input.ghost }
        saved.append(input)
        if let data = try? JSONEncoder().encode(saved) { defaults?.set(data, forKey: key) }
    }

    static func remove(ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        let saved = all(defaults: defaults).filter { $0.ghost != ghost }
        if let data = try? JSONEncoder().encode(saved) { defaults?.set(data, forKey: key) }
    }

    /// Hands the answer (nil: the user closed the box) to the widget, which gives it to the ghost on its next reload,
    /// and forgets the question
    func send(_ answer: String?, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        defaults?.set(answerID(answer), forKey: "widgetChoice.\(GhostFactory.normalize(ghost))")
        Self.remove(ghost: ghost, defaults: defaults)
    }

    /// The choice id that gives the ghost this answer (nil: the user closed the box)
    func answerID(_ answer: String?) -> String {
        [Self.answerPrefix + (answer == nil ? "0" : "1"), boxID, answer ?? ""].joined(separator: SakuraScript.choiceSeparator)
    }
}
