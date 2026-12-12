import Foundation

/// One stretch of a script spoken by one character. A script that goes back and forth
/// (\0 ... \1 ... \0 ...) is a list of turns in the order they are spoken.
struct GhostTurn: Codable, Equatable {
    /// 0 = Character A, 1 = Character B
    var character: Int
    /// What the character says; may contain [SURF:surfaceN] (expression change) and [PAGE] (both balloons cleared)
    /// markers, and [SET:name=value] / [CALC:name=expression] (the ghost changing one of its variables; see GhostDictionary)
    var text: String
}

/// A test a line can depend on, from a ghost's own logic (Kawari $(if ...), Satori ＞jump<tab>condition). Both sides
/// may hold ${name} fill-ins and %variables, filled in when the line is about to be picked (GhostDictionary.holds).
struct GhostCondition: Codable, Equatable, Hashable {
    var lhs: String
    /// "==", "!=", "<", ">", "<=", ">=" (numbers compare as numbers), or "true" / "false" (lhs is or isn't empty, "0"
    /// or "false"; rhs unused)
    var op: String
    var rhs: String = ""

    /// The opposite test, for the else branch
    var negated: GhostCondition {
        let opposite = ["==": "!=", "!=": "==", "<": ">=", ">=": "<", ">": "<=", "<=": ">", "true": "false", "false": "true"]
        return GhostCondition(lhs: lhs, op: opposite[op] ?? op, rhs: rhs)
    }
}

/// A choice the ghost offers (SakuraScript \q): its button label, and the id of what it leads to (choices.json)
struct GhostChoice: Codable, Equatable, Hashable {
    var label: String
    var id: String
}

struct GhostConversation: Codable, Equatable {
    /// Everything Character A says in the line, joined (used for previews and checks; playback uses `turns`)
    var charA_text: String
    var charA_surface: String
    var charB_text: String
    var charB_surface: String
    /// The line in speaking order. nil for lines saved before turns existed; see `orderedTurns`.
    var turns: [GhostTurn]? = nil
    /// Choices offered at the end of the line, if any
    var choices: [GhostChoice]? = nil
    /// Conditions that must all hold for the line to be played (it's one branch of the ghost's own logic)
    var when: [GhostCondition]? = nil
    /// How long the choices wait for an answer, in seconds (\![set,choicetimeout,ms]); 0 for as long as it takes
    /// (\*, or a timeout of 0); nil for the widget's usual (until the next round)
    var choiceTimeout: Double? = nil
    
    enum CodingKeys: String, CodingKey {
        case charA_text, charA_surface, charB_text, charB_surface, turns, choices, when, choiceTimeout
    }
    
    enum LegacyCodingKeys: String, CodingKey {
        case sakura_text, sakura_surface, kero_text, kero_surface
    }
    
    init(charA_text: String, charA_surface: String, charB_text: String, charB_surface: String) {
        self.charA_text = charA_text
        self.charA_surface = charA_surface
        self.charB_text = charB_text
        self.charB_surface = charB_surface
    }
    
    init(turns: [GhostTurn], charA_surface: String, charB_surface: String, choices: [GhostChoice]? = nil) {
        self.charA_text = Self.joined(turns, character: 0)
        self.charA_surface = charA_surface
        self.charB_text = Self.joined(turns, character: 1)
        self.charB_surface = charB_surface
        self.turns = turns
        self.choices = choices
    }
    
    /// One character's turns run together
    static func joined(_ turns: [GhostTurn], character: Int) -> String {
        turns.filter { $0.character == character }.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    
    /// The turns in speaking order. Lines saved before turns existed are played page by page: A, then B.
    var orderedTurns: [GhostTurn] {
        if let turns = turns { return turns }
        let pagesA = charA_text.components(separatedBy: "[PAGE]")
        let pagesB = charB_text.components(separatedBy: "[PAGE]")
        var out = [GhostTurn]()
        for i in 0 ..< max(pagesA.count, pagesB.count) {
            out.append(GhostTurn(character: 0, text: (i > 0 ? "[PAGE]" : "") + (i < pagesA.count ? pagesA[i] : "")))
            out.append(GhostTurn(character: 1, text: i < pagesB.count ? pagesB[i] : ""))
        }
        return out
    }
    
    /// The same line with every text passed through `transform`, in speaking order (turns first, when there are any,
    /// and the joined texts rebuilt from them, so both stay consistent), then the choice labels.
    func mapTexts(_ transform: (String) -> String) -> GhostConversation {
        var c = self
        if let turns = turns {
            c = GhostConversation(turns: turns.map { GhostTurn(character: $0.character, text: transform($0.text)) },
                                  charA_surface: charA_surface, charB_surface: charB_surface)
            c.when = when
        } else {
            c.charA_text = transform(charA_text)
            c.charB_text = transform(charB_text)
        }
        c.choices = choices?.map { GhostChoice(label: transform($0.label), id: $0.id) }
        c.choiceTimeout = choiceTimeout
        return c
    }
    
    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: LegacyCodingKeys.self),
           let st = try? container.decode(String.self, forKey: .sakura_text) {
            charA_text = st
            charA_surface = try container.decodeIfPresent(String.self, forKey: .sakura_surface) ?? ""
            charB_text = try container.decodeIfPresent(String.self, forKey: .kero_text) ?? ""
            charB_surface = try container.decodeIfPresent(String.self, forKey: .kero_surface) ?? ""
        } else {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            charA_text = try container.decodeIfPresent(String.self, forKey: .charA_text) ?? ""
            charA_surface = try container.decodeIfPresent(String.self, forKey: .charA_surface) ?? ""
            charB_text = try container.decodeIfPresent(String.self, forKey: .charB_text) ?? ""
            charB_surface = try container.decodeIfPresent(String.self, forKey: .charB_surface) ?? ""
            turns = try container.decodeIfPresent([GhostTurn].self, forKey: .turns)
            choices = try container.decodeIfPresent([GhostChoice].self, forKey: .choices)
            when = try container.decodeIfPresent([GhostCondition].self, forKey: .when)
            choiceTimeout = try container.decodeIfPresent(Double.self, forKey: .choiceTimeout)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(charA_text, forKey: .charA_text)
        try container.encode(charA_surface, forKey: .charA_surface)
        try container.encode(charB_text, forKey: .charB_text)
        try container.encode(charB_surface, forKey: .charB_surface)
        try container.encodeIfPresent(turns, forKey: .turns)
        try container.encodeIfPresent(choices, forKey: .choices)
        try container.encodeIfPresent(when, forKey: .when)
        try container.encodeIfPresent(choiceTimeout, forKey: .choiceTimeout)
    }
}

/// A line the widget showed, for the app's Conversation Log
struct LoggedLine: Codable, Equatable, Identifiable {
    var date: Date
    var ghost: String
    /// 0 = Character A, 1 = Character B
    var speaker: Int
    var text: String
    /// Where it was said: nil for the widget, "stage" for the app's stage
    var source: String? = nil
    var id: String { "\(date.timeIntervalSince1970)-\(speaker)-\(text.hashValue)" }
}

/// The widget's recent lines, kept in the app group. The widget lays out a round of messages ahead of time, so it
/// logs them with the times they're due; only lines whose time has come count as shown.
enum ConversationLog {
    static let maxLines = 300

    private static var url: URL? {
        GhostFactory.containerURL?.appendingPathComponent("ConversationLog.json")
    }

    static func load() -> [LoggedLine] {
        guard let url = url, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([LoggedLine].self, from: data)) ?? []
    }

    private static func save(_ lines: [LoggedLine]) {
        guard let url = url, let data = try? JSONEncoder().encode(Array(lines.suffix(maxLines))) else { return }
        try? data.write(to: url)
    }

    /// Lines shown up to now, oldest first
    static func shown(now: Date = Date()) -> [LoggedLine] { load().filter { $0.date <= now } }

    /// Records the lines a new timeline for `ghost` will show. That ghost's lines logged for times that haven't come
    /// yet are dropped first (the new timeline replaces them; other ghosts' widgets keep theirs), and the line on
    /// screen now isn't logged twice.
    static func record(_ upcoming: [LoggedLine], ghost: String, now: Date) {
        coordinated { save(merged(load(), upcoming: upcoming, ghost: ghost, now: now)) }
    }

    /// Adds lines shown just now (the app's stage), after anything already logged
    static func append(_ lines: [LoggedLine]) {
        guard !lines.isEmpty else { return }
        coordinated { save(load() + lines) }
    }

    /// The app and the widget both write the log: one at a time
    private static func coordinated(_ body: () -> Void) {
        guard let url = url else { return }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &error) { _ in body() }
        if error != nil { body() }
    }

    /// The log with a new timeline's lines for `ghost` recorded (see `record`)
    static func merged(_ log: [LoggedLine], upcoming: [LoggedLine], ghost: String, now: Date) -> [LoggedLine] {
        var lines = log.filter { $0.date <= now || $0.ghost != ghost }
        for line in upcoming {
            if line.date <= now, let last = lines.last(where: { $0.ghost == line.ghost && $0.date <= now }),
               last.speaker == line.speaker, last.text == line.text { continue }
            lines.append(line)
        }
        // Widgets showing different ghosts log in turns, so keep the log in time order (stable for equal times)
        return lines.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
    }

    static func clear() { save([]) }
}
