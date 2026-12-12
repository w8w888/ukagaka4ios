import Foundation

/// Where the stage's scripts come from: the ghost's own engine (`EngineBrain`, phase D) or its imported lines
/// (`LinesBrain`, for ghosts without an engine, such as Mr. Beaver). Each call returns a script to play, or nil.
@MainActor
protocol StageBrain: AnyObject {
    /// The greeting when the stage opens; `instead` an event SSP boots a ghost with when it comes another way
    /// (OnGhostChanged, OnGhostCalled, OnVanished), the usual greeting when the ghost doesn't answer it
    func boot(instead: StageBoot?) async -> String?
    /// Called every second; `canTalk` when nothing is playing. A ghost may speak up on its own.
    func tick(canTalk: Bool, now: Date) async -> String?
    /// A tap on a character (0 main, 1 partner) on a part of its shell ("Head", or "" for none)
    func tap(character: Int, part: String) async -> String?
    /// A stroke across a part (petting)
    func stroke(character: Int, part: String) async -> String?
    /// A choice or anchor tapped in a balloon
    func choose(_ link: StageLink) async -> String?
    /// An input box answered (`text`), or closed (nil)
    func answer(input: StageInput, text: String?) async -> String?
    /// A timer the script set (\![timerraise]) went off
    func raise(_ event: String, references: [String]) async -> String?
    /// The stage is closing. `showGoodbye` false when the app is leaving the foreground (the goodbye isn't shown, but
    /// the ghost still gets to save). Returns the goodbye to play, if shown.
    func close(showGoodbye: Bool) async -> String?
    /// Carries on without a greeting (back from a moment away, or after Settings): the ghost is loaded, not booted again
    func resume() async
    /// A right click (two fingers) on a character: the ghost's answer, or nil, when the stage shows its own menu
    func rightClick(character: Int, part: String) async -> String?
    /// The user typed something to the ghost (OnCommunicate)
    func communicate(_ text: String) async -> String?
    /// One of the ghost's resources (sakura.recommendsites, …)
    func resource(_ id: String) async -> String?
    /// Any other event, by its id (OnShellChanged, OnChoiceTimeout, …)
    func event(_ id: String, references: [String]) async -> String?
    /// Something the ghost is told without answering (OnSurfaceChange, …)
    func notify(_ id: String, references: [String]) async
    /// Whether the ghost wants to hear other ghosts talk (its `otherghosttalk` resource), as SSP asks
    func hearsOtherGhosts() async -> Bool
    /// `close` didn't finish in time (the engine is stuck): let go of the ghost without it
    func abandon()
    /// The ghost set whether it hears other ghosts (\![set,otherghosttalk,true|false|before|after])
    func setHearsOtherGhosts(_ value: String)
    /// What other ghosts are told about it when it talks (OnOtherGhostTalk): its name, its main character's, and
    /// the event its last script answered with that event's references. Nil when it has no engine to ask.
    func speaker() async -> StageSpeaker?
}

/// An event a ghost is booted with in place of OnBoot, and its references
struct StageBoot: Equatable {
    var event: String
    var references: [String]
}

/// A ghost that talked, as the ghosts that hear it are told (OnOtherGhostTalk's references)
struct StageSpeaker: Equatable {
    var ghost: String
    var sakura: String
    var event = ""
    var references: [String] = []

    /// Reference0 the ghost, 1 its main character, 2 flags (none here), 3 the event, 4 the script, 5 the event's
    /// references (separated by byte 1), as SSP sends them
    func references(script: String) -> [String] {
        [ghost, sakura, "", event, script, references.joined(separator: "\u{1}")]
    }
}

extension StageBrain {
    func resume() async {}
    func rightClick(character: Int, part: String) async -> String? { nil }
    func communicate(_ text: String) async -> String? { nil }
    func resource(_ id: String) async -> String? { nil }
    func event(_ id: String, references: [String]) async -> String? { await raise(id, references: references) }
    func notify(_ id: String, references: [String]) async {}
    func hearsOtherGhosts() async -> Bool { false }
    func abandon() {}
    func setHearsOtherGhosts(_ value: String) {}
    func speaker() async -> StageSpeaker? { nil }

    /// Whether a value of `otherghosttalk` means hearing (true, before and after do)
    nonisolated static func hears(_ value: String) -> Bool { ["true", "before", "after"].contains(value.lowercased()) }
}

/// A ghost without an engine on the stage: its imported lines, picked as the widget picks them (greetings, random
/// talk, tap reactions, choices), with its memory and variables kept in `GhostMemory` like the widget's.
@MainActor
final class LinesBrain: StageBrain {
    let ghost: String
    private let defaults: UserDefaults?
    private let groupURL: URL?
    private var dictionary: GhostDictionary
    private var memory: GhostMemory
    private let events: [String: [GhostConversation]]
    private let touch: [String: [GhostConversation]]
    private let choices: [String: [GhostConversation]]
    /// The ghost's talk (dialogues.json, in English when that's applied)
    private let talk: [GhostConversation]
    private let userName: String
    private var lastTalk = Date()
    /// Seconds between talks when the ghost is left alone
    var talkInterval: TimeInterval = 40

    init(ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, groupURL: URL? = GhostFactory.containerURL, now: Date = Date()) {
        self.ghost = GhostFactory.normalize(ghost)
        self.defaults = defaults
        self.groupURL = groupURL
        memory = GhostMemory.load(self.ghost, defaults: defaults, now: now)
        dictionary = GhostDictionary.load(ghostName: self.ghost, groupURL: groupURL)
        dictionary.variables = memory.variables
        dictionary.memory = memory.words(on: now)
        events = GhostDictionary.loadEvents("events.json", ghostName: self.ghost, groupURL: groupURL)
        touch = GhostDictionary.loadEvents("touch.json", ghostName: self.ghost, groupURL: groupURL)
        choices = GhostDictionary.loadEvents("choices.json", ghostName: self.ghost, groupURL: groupURL)
        talk = GhostFactory.getGhost(name: self.ghost).getConversations(groupURL: groupURL, bundle: nil)
        userName = GhostDictionary.userName(ghostName: self.ghost, groupURL: groupURL)
        lastTalk = now
    }

    private func pick(_ lines: [GhostConversation]?, now: Date = Date()) -> GhostConversation? {
        lines?.filter { dictionary.holds($0, date: now) }.randomElement()
    }

    /// A line played: counted, its variables kept, and turned into a script
    private func played(_ line: GhostConversation?, spot: String? = nil, now: Date = Date()) -> String? {
        guard let line else { return nil }
        memory.topics += 1
        dictionary.memory = memory.words(on: now, spot: spot)
        dictionary.variables = memory.variables
        let shown = dictionary.play(line, userName: userName, date: now)
        memory.variables = dictionary.variables
        memory.save(ghost, defaults: defaults)
        lastTalk = now
        return SakuraScript.script(from: shown)
    }

    /// Converted lines have no events for arriving another way: the usual greeting
    func boot(instead: StageBoot?) async -> String? {
        let now = Date()
        // The widget's mark (WidgetPlayback.firstBootKey): one introduction per ghost, wherever it plays first
        let firstBootKey = "firstBootPlayed.\(ghost)"
        if !(defaults?.bool(forKey: firstBootKey) ?? false), let intro = pick(events["firstboot"], now: now) {
            defaults?.set(true, forKey: firstBootKey)
            return played(intro, now: now)
        }
        let day = Calendar.current.dateComponents([.month, .day, .hour], from: now)
        let greeting = pick(events[String(format: "date.%02d%02d", day.month ?? 0, day.day ?? 0)], now: now)
            ?? pick(events[String(format: "greeting.%02d", day.hour ?? 0)], now: now)
            ?? pick(talk, now: now)
        return played(greeting, now: now)
    }

    func tick(canTalk: Bool, now: Date) async -> String? {
        guard canTalk, now.timeIntervalSince(lastTalk) >= talkInterval else { return nil }
        return played(pick(talk, now: now), now: now)
    }

    func tap(character: Int, part: String) async -> String? {
        let spot = part.isEmpty ? "\(character)" : "\(character).\(part.lowercased())"
        _ = memory.touched(spot)
        return played(pick(touch["touch.\(spot)"]) ?? pick(touch["touch.\(character)"]), spot: spot)
    }

    func stroke(character: Int, part: String) async -> String? { nil }

    func choose(_ link: StageLink) async -> String? {
        guard case .choice(_, let id, _) = link else { return nil }
        return played(pick(choices[id]))
    }

    func answer(input: StageInput, text: String?) async -> String? { nil }
    func raise(_ event: String, references: [String]) async -> String? { nil }

    func close(showGoodbye: Bool) async -> String? {
        memory.save(ghost, defaults: defaults)
        return nil
    }
}
