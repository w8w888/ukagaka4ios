import Foundation
import ShioriEngines
import WidgetKit

/// The ghost's engine, run on its own actor so a slow answer never holds up the stage's drawing. Every call to the
/// host happens here, one at a time (the host isn't thread-safe).
actor EngineWorker {
    private var host: ShioriHost?

    /// Loads the ghost; false if it can't be loaded (or the widget kept it busy past `lockTimeout`)
    func open(folder: URL, environment: ShioriHost.Environment) -> Bool {
        host = try? ShioriHost(directory: folder, environment: environment)
        return host != nil
    }

    func boot(firstTime: Bool, instead: StageBoot?) -> String? {
        host?.boot(firstTime: firstTime, instead: instead.map { (id: $0.event, references: $0.references) })
    }
    func second(canTalk: Bool, idle: Int) -> String? { host?.secondChange(canTalk: canTalk, idleSeconds: idle) }
    func timeSignal() -> String? { host?.timeSignal() }
    func tap(character: Int, part: String) -> String? { host?.tap(character: character, part: part) }
    func stroke(character: Int, part: String) -> String? { host?.stroke(character: character, part: part) }
    func click(character: Int, part: String, button: Int) -> String? { host?.click(character: character, part: part, button: button) }
    func communicate(_ text: String) -> String? { host?.communicate(text) }
    func resource(_ id: String) -> String? { host?.resource(id) }
    func choose(title: String, id: String, arguments: [String]) -> String? { host?.choose(title: title, id: id, arguments: arguments) }
    func anchor(text: String, id: String, arguments: [String]) -> String? { host?.anchor(text: text, id: id, arguments: arguments) }
    func answer(id: String, text: String) -> String? { host?.answerInput(id: id, text: text) }
    func cancel(id: String) -> String? { host?.cancelInput(id: id) }
    func raise(_ event: String, _ references: [String]) -> String? { host?.script(for: event, references) }
    func notify(_ event: String, _ references: [String]) { host?.notify(event, references) }
    func speaker() -> StageSpeaker? {
        guard let host else { return nil }
        return StageSpeaker(ghost: host.ghostName, sakura: host.sakuraName, event: host.lastSpoken?.id ?? "",
                            references: host.lastSpoken?.references ?? [])
    }

    /// OnClose's goodbye (if wanted), then unloads: the ghost saves and the folder is free again
    func close(goodbye: Bool) -> String? {
        let script = goodbye ? host?.goodbye() : nil
        host?.close()
        host = nil
        return script
    }
}

/// A ghost running on its own engine on the stage (Stage_Plan.md phase D). While the stage is open it holds a lease
/// on the ghost, so the widget leaves the engine alone, and a running mark of its own (`runningKey`).
@MainActor
final class EngineBrain: StageBrain {
    let ghost: String
    private let defaults: UserDefaults?
    private let groupURL: URL?
    private let worker = EngineWorker()
    private var opened = false
    /// When the engine last failed to load: it isn't tried again for `retryAfter` (each try can wait for the lock)
    private var failedAt: Date?
    static let retryAfter: TimeInterval = 30
    private var lastLease = Date.distantPast
    private var lastHour: Int
    private var lastActivity = Date()

    /// How long a lease lasts, and how often it's renewed while the stage is open
    static let leaseLength: TimeInterval = 30
    static let leaseRenewal: TimeInterval = 10

    /// Set while the stage has the ghost's engine loaded. Unlike the widget's running mark, one left behind isn't taken
    /// as a crash straight away: the app also ends that way when Xcode stops it, or iOS ends it. Only `crashLimit`
    /// such ends in a row turn the engine off (the widget's crash notice then shows in Settings).
    static func runningKey(_ ghost: String) -> String { "stageEngineRunning.\(GhostFactory.normalize(ghost))" }
    static func endsKey(_ ghost: String) -> String { "stageEngineEnds.\(GhostFactory.normalize(ghost))" }
    static let crashLimit = 2

    /// Nil when the ghost has no engine to run (or its engine is off or crashed): use `LinesBrain`
    init?(ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, groupURL: URL? = GhostFactory.containerURL) {
        // The app ended with this ghost's engine loaded last time: counted, and switched off after a few in a row
        if defaults?.object(forKey: Self.runningKey(ghost)) != nil {
            defaults?.removeObject(forKey: Self.runningKey(ghost))
            let ends = (defaults?.integer(forKey: Self.endsKey(ghost)) ?? 0) + 1
            if ends >= Self.crashLimit {
                defaults?.set(true, forKey: GhostEngineSession.crashedKey(ghost))
                defaults?.removeObject(forKey: Self.endsKey(ghost))
            } else {
                defaults?.set(ends, forKey: Self.endsKey(ghost))
            }
        }
        guard GhostEngineSession.isActive(ghost, defaults: defaults, groupURL: groupURL) else { return nil }
        self.ghost = GhostFactory.normalize(ghost)
        self.defaults = defaults
        self.groupURL = groupURL
        lastHour = Calendar.current.component(.hour, from: Date())
    }

    /// Takes the ghost: the lease first (so the widget stops reaching for it), then the engine
    private func open() async -> Bool {
        if opened { return true }
        if let failedAt, Date().timeIntervalSince(failedAt) < Self.retryAfter { return false }
        guard let folder = GhostEngineSession.folder(for: ghost, groupURL: groupURL) else { return false }
        renewLease(now: Date())
        var environment = GhostEngineSession.environment(for: ghost, defaults: defaults, groupURL: groupURL)
        environment.answersInputBoxes = false
        // The widget may be in the middle of a round: wait for it to finish
        environment.lockTimeout = .seconds(8)
        defaults?.set(true, forKey: Self.runningKey(ghost))
        opened = await worker.open(folder: folder, environment: environment)
        if !opened {
            failedAt = Date()
            defaults?.removeObject(forKey: Self.runningKey(ghost))
            GhostEngineSession.setLease(ghost, until: nil, defaults: defaults)
        }
        return opened
    }

    private func renewLease(now: Date) {
        guard now.timeIntervalSince(lastLease) >= Self.leaseRenewal else { return }
        lastLease = now
        GhostEngineSession.setLease(ghost, until: now.addingTimeInterval(Self.leaseLength), defaults: defaults)
    }

    func boot(instead: StageBoot?) async -> String? {
        guard await open() else { return nil }
        let key = "firstBootPlayed.\(ghost)"
        let first = !(defaults?.bool(forKey: key) ?? false)
        defaults?.set(true, forKey: key)
        return await worker.boot(firstTime: first, instead: instead)
    }

    func resume() async { _ = await open() }

    func tick(canTalk: Bool, now: Date) async -> String? {
        guard opened else { return nil }
        renewLease(now: now)
        // The time signal as the hour turns, as SSP sends it
        let hour = Calendar.current.component(.hour, from: now)
        if hour != lastHour {
            lastHour = hour
            if canTalk, TimeOfDay.signalsTheHour(defaults), let signal = await worker.timeSignal() { return signal }
        }
        let idle = Int(now.timeIntervalSince(lastActivity))
        let talk = await worker.second(canTalk: canTalk, idle: idle)
        if talk != nil { remember(talked: true) }
        return talk
    }

    /// Counts a tap or a talk in the ghost's memory (GhostMemory), as the widget does; only the stage writes it now
    private func remember(tap spot: String? = nil, talked: Bool = false) {
        var memory = GhostMemory.load(ghost, defaults: defaults)
        if let spot { _ = memory.touched(spot) }
        if talked { memory.topics += 1 }
        memory.save(ghost, defaults: defaults)
    }

    func tap(character: Int, part: String) async -> String? {
        lastActivity = Date()
        remember(tap: part.isEmpty ? "\(character)" : "\(character).\(part.lowercased())")
        guard await open() else { return nil }
        return await worker.tap(character: character, part: part)
    }

    func stroke(character: Int, part: String) async -> String? {
        lastActivity = Date()
        guard await open() else { return nil }
        return await worker.stroke(character: character, part: part)
    }

    func rightClick(character: Int, part: String) async -> String? {
        lastActivity = Date()
        guard await open() else { return nil }
        return await worker.click(character: character, part: part, button: 1)
    }

    func communicate(_ text: String) async -> String? {
        lastActivity = Date()
        guard await open() else { return nil }
        return await worker.communicate(text)
    }

    func resource(_ id: String) async -> String? {
        guard await open() else { return nil }
        return await worker.resource(id)
    }

    func choose(_ link: StageLink) async -> String? {
        lastActivity = Date()
        guard await open() else { return nil }
        switch link {
        case .choice(let label, let id, let arguments):
            // \q[label,script:…] is a script to play, not an event
            if id.hasPrefix("script:") { return String(id.dropFirst("script:".count)) }
            return await worker.choose(title: label, id: id, arguments: arguments)
        case .anchor(let words, let id, let arguments):
            return await worker.anchor(text: words, id: id, arguments: arguments)
        case .url:
            return nil
        }
    }

    func answer(input: StageInput, text: String?) async -> String? {
        lastActivity = Date()
        guard await open() else { return nil }
        if let text { return await worker.answer(id: input.id, text: text) }
        return await worker.cancel(id: input.id)
    }

    private var hears: Bool?

    func hearsOtherGhosts() async -> Bool {
        if let hears { return hears }
        hears = Self.hears(await resource("otherghosttalk") ?? "")
        return hears!
    }

    func setHearsOtherGhosts(_ value: String) { hears = Self.hears(value) }

    func speaker() async -> StageSpeaker? {
        guard opened else { return nil }
        return await worker.speaker()
    }

    func notify(_ id: String, references: [String]) async {
        guard opened else { return }
        await worker.notify(id, references)
    }

    func raise(_ event: String, references: [String]) async -> String? {
        guard opened else { return nil }
        return await worker.raise(event, references)
    }

    /// The engine didn't close in time: the widget gets the ghost back once the engine lets go of its folder. The
    /// running mark stays, so an engine that keeps getting stuck is switched off (`crashLimit`).
    func abandon() {
        opened = false
        GhostEngineSession.setLease(ghost, until: nil, defaults: defaults)
        GhostEngineSession.setStageLine(nil, ghost: ghost, defaults: defaults)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Gives the ghost back: its goodbye (if shown), unload (it saves), the marks cleared, and the widget told to start
    /// a fresh round from what the ghost now remembers
    func close(showGoodbye: Bool) async -> String? {
        guard opened else { GhostEngineSession.setLease(ghost, until: nil, defaults: defaults); return nil }
        let goodbye = await worker.close(goodbye: showGoodbye)
        opened = false
        // A clean close: the ends counted so far didn't come from the engine
        defaults?.removeObject(forKey: Self.runningKey(ghost))
        defaults?.removeObject(forKey: Self.endsKey(ghost))
        GhostEngineSession.setLease(ghost, until: nil, defaults: defaults)
        GhostEngineSession.setStageLine(nil, ghost: ghost, defaults: defaults)
        lastLease = .distantPast
        // A fresh widget round (it greets you again, as each start of a baseware does: Stage_Plan.md S4)
        for key in ["widgetBatch", "widgetBatchStart"] { defaults?.removeObject(forKey: "\(key).\(ghost)") }
        WidgetCenter.shared.reloadAllTimelines()
        return goodbye
    }
}
