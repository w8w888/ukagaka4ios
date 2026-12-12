import WidgetKit
import SwiftUI

struct GhostEntry: TimelineEntry, Equatable {
    static func == (lhs: GhostEntry, rhs: GhostEntry) -> Bool {
        return lhs.date == rhs.date && lhs.conversation == rhs.conversation && lhs.showCharB == rhs.showCharB && lhs.charBVisible == rhs.charBVisible && lhs.ghost == rhs.ghost && lhs.needsSetup == rhs.needsSetup
            && lhs.third == rhs.third
    }
    let date: Date
    let conversation: GhostConversation
    /// Character B is speaking (show B's bubble)
    let showCharB: Bool
    /// Character B is on screen. B stays on screen once he has spoken, so this can be true while showCharB is false.
    var charBVisible: Bool = true
    /// The ghost this widget shows (Edit Widget > Ghost, else the one selected in the app)
    var ghost: String = GhostDialogueStore.shared.ghostName
    /// The ghost isn't installed yet (the app hasn't been opened since it was installed): ask the user to open it
    var needsSetup = false
    /// A third character (\p[2] and up), while it's on screen
    var third: ThirdCharacter? = nil

    /// The same frame at another time
    func at(_ date: Date) -> GhostEntry {
        GhostEntry(date: date, conversation: conversation, showCharB: showCharB, charBVisible: charBVisible, ghost: ghost, needsSetup: needsSetup, third: third)
    }

    /// With Day and Night on, the last frame again every 20 minutes until `until`, so the background's light keeps
    /// moving while the widget holds it (the fades follow what's said, so a repeated frame changes only the light)
    static func lit(_ entries: [GhostEntry], until: Date, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> [GhostEntry] {
        guard DayCycle.onWidget(defaults), let last = entries.last else { return entries }
        var lit = entries, date = last.date.addingTimeInterval(20 * 60)
        while date < until, lit.count < entries.count + 72 {
            lit.append(last.at(date))
            date.addTimeInterval(20 * 60)
        }
        return lit
    }

    /// Shown until the app has installed the widget's ghost. The app reloads every widget once it has.
    static func setup(ghost: String) -> GhostEntry {
        GhostEntry(date: Date(), conversation: GhostConversation(charA_text: "", charA_surface: "surface0", charB_text: "", charB_surface: "surface10"),
                   showCharB: false, charBVisible: false, ghost: ghost, needsSetup: true)
    }
}

/// A character beyond the main two (\p[2] and up; the widget shows one at a time): which, what it says now (empty
/// once its balloon has been cleared) and its surface (nil for the shell's default for it)
struct ThirdCharacter: Codable, Equatable {
    var index: Int
    var text: String
    var surface: String?
}

/// One message on screen: what each character says/shows, and how long it stays up.
struct WidgetFrame: Codable {
    var textA: String
    var textB: String
    var surfaceA: String
    var surfaceB: String
    var showCharB: Bool
    var charBVisible: Bool = true
    var duration: TimeInterval
    /// Who says this message's new text (0 = A, 1 = B), for the Conversation Log; nil for placeholders
    var speaker: Int? = nil
    /// Choices shown as buttons with this message (the last one of a line that offers them)
    var choices: [GhostChoice]? = nil
    /// How long those choices wait (GhostConversation.choiceTimeout)
    var choiceTimeout: Double? = nil
    /// A third character on screen
    var third: ThirdCharacter? = nil

    /// The text of whoever said this message (`speaker`)
    var spokenText: String { speaker == 0 ? textA : speaker == 1 ? textB : third?.text ?? "" }
}

/// How the widget plays conversations:
/// - Each timeline is a "batch" of `topicsPerBatch` topics, handed to WidgetKit as one timeline with an entry
///   per message. WidgetKit shows each entry at its date without reloading, so this costs one reload per batch
///   instead of one per message (reloads are budgeted; short `.after` policies are not honoured).
/// - After the last message the widget holds on it. It moves on to a new batch when the user taps,
///   or on its own after the "Topic Turn" interval.
/// - A tap mid-batch skips to the next message.
enum WidgetPlayback {
    static let batchKey = "widgetBatch"
    static let batchStartKey = "widgetBatchStart"
    static let advanceKey = "widgetAdvanceRequested"
    /// Set once Character B has spoken; until then he is kept off screen so his first appearance fades in.
    static let charBEnteredKey = "widgetCharBEntered"
    /// "yyyy-MM-dd-HH" of the last hour whose time-signal line was played (or skipped by a greeting)
    static let lastHourlyKey = "widgetLastHourly"
    /// "C.part" or "C" set by TouchIntent: play that touch reaction on the next reload
    static let touchKey = "widgetTouch"
    /// Choice id set by ChoiceIntent: play what that choice leads to on the next reload
    static let choiceKey = "widgetChoice"
    /// "yyyy-ghost" once the user's birthday line has been played that year by that ghost (kept across Apply, so it plays once)
    static let birthdayKey = "widgetBirthday"
    /// Set once the ghost's introduction ("firstboot" event) has played, per ghost. Not cleared by Apply, so it plays once.
    static let firstBootKey = "firstBootPlayed"
    static let topicsPerBatch = 3

    /// Playback state is kept per ghost, since each widget can show a different ghost: "widgetBatch.Mayura", ...
    /// An empty ghost means the one selected in the app.
    static func key(_ base: String, _ ghost: String) -> String {
        "\(base).\(GhostFactory.normalize(ghost.isEmpty ? GhostDialogueStore.shared.ghostName : ghost))"
    }
}

struct Provider: AppIntentTimelineProvider {
    let defaults = GhostFactory.sharedDefaults

    /// The ghost a widget shows: the one chosen in Edit Widget, else (or once that ghost is deleted) the one selected in the app
    func ghostName(for configuration: GhostWidgetConfiguration) -> String {
        if let chosen = configuration.ghost?.id, GhostFactory.installedGhostNames().contains(GhostFactory.normalize(chosen)) {
            return GhostFactory.normalize(chosen)
        }
        return GhostFactory.normalize(GhostDialogueStore.shared.ghostName)
    }

    func placeholder(in context: Context) -> GhostEntry {
        let ghost = GhostDialogueStore.shared.ghostName
        guard GhostFactory.isInstalled(ghost) else { return .setup(ghost: ghost) }
        return GhostEntry(date: Date(), conversation: GhostDialogueStore.shared.randomConversation(ghost: ghost), showCharB: true, ghost: ghost)
    }

    func snapshot(for configuration: GhostWidgetConfiguration, in context: Context) async -> GhostEntry {
        let ghost = ghostName(for: configuration)
        guard GhostFactory.isInstalled(ghost) else { return .setup(ghost: ghost) }
        return GhostEntry(date: Date(), conversation: GhostDialogueStore.shared.randomConversation(ghost: ghost), showCharB: true, ghost: ghost)
    }

    func timeline(for configuration: GhostWidgetConfiguration, in context: Context) async -> Timeline<GhostEntry> {
        let ghost = ghostName(for: configuration)
        // Nothing to play until the app has installed the ghost. The app reloads the widgets when it has; checking
        // again now and then covers a reload that doesn't arrive.
        guard GhostFactory.isInstalled(ghost) else {
            return Timeline(entries: [.setup(ghost: ghost)], policy: .after(Date().addingTimeInterval(30 * 60)))
        }
        return makeTimeline(ghost: ghost, followsApp: configuration.ghost == nil || GhostFactory.normalize(configuration.ghost?.id ?? "") != ghost)
    }

    /// The space each character's balloon has for text (see BalloonLayout), from the balloon settings.
    func textBox(character: String, ghost: String, variant: Int = 0) -> BalloonLayout.TextBox {
        // The ghost's own layout (GhostLayout), else the global settings
        let layout = GhostLayout.load(ghost, defaults: defaults) ?? [:]
        func value(_ key: String) -> Any? { layout[key] ?? defaults?.object(forKey: key) }
        func number(_ key: String, _ fallback: Double) -> Double { value(key) as? Double ?? fallback }
        // Max width/height used to be shared by both characters
        let sharedWidth = number("bubbleMaxWidth", 220), sharedHeight = number("bubbleMaxHeight", 300)
        return BalloonLayout.textBox(
            balloon: value("activeBalloon\(character)") as? String ?? "None", character: character, variant: variant,
            flip: value("flipBalloon\(character)") as? Bool ?? false,
            keepShape: value("balloonFixed\(character)") as? Bool ?? true, scale: number("balloonScale\(character)", 0.5),
            maxWidth: number("bubbleMaxWidth\(character)", sharedWidth), maxHeight: number("bubbleMaxHeight\(character)", sharedHeight),
            padding: number("bubblePadding\(character)", 16), fontSize: number("fontSize\(character)", 11))
    }

    func extractSurfaceAndText(from input: String, currentSurface: String) -> (String, String) {
        var text = input
        var surface = currentSurface
        while let range = text.range(of: "\\[SURF:(.*?)\\]", options: .regularExpression) {
            let match = String(text[range])
            surface = String(match.dropFirst(6).dropLast(1))
            text.removeSubrange(range)
        }
        return (surface, text)
    }

    /// How long a message stays up. With "Scale Time to Message Length" on, longer messages stay longer:
    /// a short pause plus the time to read it at the reading speed, but never less than the minimum.
    func messageDuration(for text: String) -> TimeInterval {
        let minimum = defaults?.object(forKey: "conversationFrequency") as? Double ?? 3.0
        let scaled = defaults?.object(forKey: "dynamicTiming") as? Bool ?? true
        guard scaled else { return minimum }
        let charsPerSecond = max(defaults?.object(forKey: "readingSpeed") as? Double ?? 8.0, 1.0)
        let length = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        return max(minimum, 1.0 + Double(length) / charsPerSecond)
    }

    /// While the app's stage has the ghost (until `until`): what it last said there, message by message (Stage_Plan.md
    /// S2b), else the message the current round is on
    func heldTimeline(ghost: String, until: Date, now: Date) -> Timeline<GhostEntry> {
        if let said = GhostEngineSession.stageLine(ghost, defaults: defaults), now.timeIntervalSince(said.date) < 10 * 60 {
            let frames = frames(for: said.line, ghost: ghost)
            if !frames.isEmpty {
                var entries = [GhostEntry](), offset = 0.0, bPresent = false
                for (i, f) in frames.enumerated() {
                    bPresent = bPresent || f.showCharB
                    let date = said.date.addingTimeInterval(offset)
                    offset += f.duration
                    // Messages already over are skipped; the one on now shows at once
                    if i < frames.count - 1, said.date.addingTimeInterval(offset) <= now { continue }
                    let convo = GhostConversation(charA_text: f.textA, charA_surface: f.surfaceA, charB_text: f.textB, charB_surface: f.surfaceB)
                    entries.append(GhostEntry(date: max(date, now), conversation: convo, showCharB: f.showCharB, charBVisible: bPresent, ghost: ghost, third: f.third))
                }
                return Timeline(entries: GhostEntry.lit(entries, until: until, defaults: defaults), policy: .after(until.addingTimeInterval(1)))
            }
        }
        let batch = loadBatch(ghost: ghost)
        let start = defaults?.object(forKey: WidgetPlayback.key(WidgetPlayback.batchStartKey, ghost)) as? Date ?? now
        var elapsed = now.timeIntervalSince(start), index = 0
        while index < batch.count - 1, elapsed >= batch[index].duration { elapsed -= batch[index].duration; index += 1 }
        let entry: GhostEntry
        if batch.indices.contains(index) {
            let f = batch[index]
            var convo = GhostConversation(charA_text: f.textA, charA_surface: f.surfaceA, charB_text: f.textB, charB_surface: f.surfaceB)
            convo.choices = f.choices
            entry = GhostEntry(date: now, conversation: convo, showCharB: f.showCharB, charBVisible: f.charBVisible, ghost: ghost, third: f.third)
        } else {
            entry = GhostEntry(date: now, conversation: GhostConversation(charA_text: "", charA_surface: "surface0", charB_text: "", charB_surface: "surface10"),
                               showCharB: false, ghost: ghost)
        }
        return Timeline(entries: GhostEntry.lit([entry], until: until, defaults: defaults), policy: .after(until.addingTimeInterval(1)))
    }

    /// The most a page's pauses add to its time on screen, so a ghost that waits a lot doesn't hold the widget
    static let maxPause: TimeInterval = 8
    /// A pause at least this long (seconds) shows the words before it on their own, the rest following after it
    static let beatPause: TimeInterval = 0.6

    /// Seconds to read `text` at the reading speed (no minimum)
    func readingTime(_ text: String) -> TimeInterval {
        let charsPerSecond = max(defaults?.object(forKey: "readingSpeed") as? Double ?? 8.0, 1.0)
        return Double(text.trimmingCharacters(in: .whitespacesAndNewlines).count) / charsPerSecond
    }

    /// Splits one conversation into on-screen messages, turn by turn in speaking order. Each message shows the
    /// speaker's new text with the other character's last line still up, until a page break clears both balloons.
    func frames(for conversation: GhostConversation, ghost: String) -> [WidgetFrame] {
        let autoPaginate = defaults?.object(forKey: "autoPaginate") as? Bool ?? true
        // An optional cap on top of what fits; the slider's top value means no cap
        let charsPerPage = defaults?.object(forKey: "charsPerPage") as? Double ?? BalloonLayout.noPageCap
        let cap = charsPerPage >= BalloonLayout.noPageCap ? Int.max : Int(charsPerPage)
        let boxes = [textBox(character: "A", ghost: ghost), textBox(character: "B", ghost: ghost)]

        // Surfaces asked for may be aliases of others (sakura.surface.alias)
        let shell = (defaults?.dictionary(forKey: "ghostShellMap") as? [String: String])?[GhostFactory.normalize(ghost)] ?? "master"
        let aliases = SurfaceAliases.load(ghost: ghost, shell: shell)
        var surfA = aliases.resolve(name: conversation.charA_surface, character: 0)
        var surfB = aliases.resolve(name: conversation.charB_surface, character: 1)
        var textA = "", textB = ""
        // A third character, once one speaks (it stays on screen to the end of the line)
        var third: ThirdCharacter?
        var result = [WidgetFrame]()
        // The balloon number each character is on (\b[n]); it holds through the line
        var balloons = [0, 0]

        for turn in conversation.orderedTurns {
            // A font change (\f) holds to the end of the turn, so a message it runs into starts with it
            var style = FontStyle()
            for (i, page) in turn.text.components(separatedBy: "[PAGE]").enumerated() {
                if i > 0 { textA = ""; textB = ""; third?.text = "" }
                let n = turn.character
                if n >= 2, third?.index != n { third = ThirdCharacter(index: n, text: "", surface: nil) }
                var (surf, raw) = extractSurfaceAndText(from: page, currentSurface: n == 0 ? surfA : n == 1 ? surfB : third?.surface ?? "")
                if page.contains("[SURF:") { surf = aliases.resolve(name: surf, character: n) }
                if n == 0 { surfA = surf } else if n == 1 { surfB = surf } else if !surf.isEmpty { third?.surface = surf }
                // A balloon change applies to the page it's in; the page is cut to that balloon's size
                let who = n == 0 ? 0 : 1
                let (asked, unballooned) = SakuraScript.balloon(in: raw)
                if let asked { balloons[who] = asked }
                let box = balloons[who] == 0 ? boxes[who] : textBox(character: who == 0 ? "A" : "B", ghost: ghost, variant: balloons[who])
                let balloonMarker = balloons[who] == 0 ? "" : "[BALLOON:\(balloons[who])]"
                // The ghost's own pauses (\w, \_w): a long one shows the words so far and the rest follows in the same
                // balloon, as it would on a desktop; short ones keep the message up a little longer
                let beats = SakuraScript.beats(unballooned, beatPause: Self.beatPause, maxPause: Self.maxPause)
                let startStyle = style
                var finished = 0  // pages already full before this beat
                var chunks = [String]()
                for (k, beat) in beats.enumerated() {
                    let text = beat.shown.trimmingCharacters(in: .whitespacesAndNewlines)
                    chunks = (autoPaginate ? BalloonLayout.pages(text, in: box, cap: cap) : [text]).filter { !$0.isEmpty }
                    let first = min(finished, max(chunks.count - 1, 0))
                    for j in first ..< chunks.count {
                        let chunk = chunks[j]
                        let pageStyle = chunks[..<j].reduce(startStyle) { FontStyle.after($1, from: $0) }
                        let styled = balloonMarker + (pageStyle == FontStyle() ? "" : pageStyle.marker) + chunk
                        if n == 0 { textA = styled } else if n == 1 { textB = styled } else { third?.text = styled }
                        // A page shown whole is read whole; one that has grown, only what's new
                        let grown = k > 0 && j == first
                        let read = grown ? beat.added : FontStyle.plain(chunk)
                        let duration: TimeInterval
                        if j < chunks.count - 1 { duration = messageDuration(for: read) }
                        else if k < beats.count - 1 { duration = max(readingTime(read), 0.5) + beat.wait }
                        else { duration = (grown ? max(readingTime(read) + 1, 1.5) : messageDuration(for: read)) + beat.wait }
                        result.append(WidgetFrame(textA: textA, textB: textB, surfaceA: surfA, surfaceB: surfB, showCharB: !textB.isEmpty, duration: duration, speaker: max(n, 0), third: third))
                    }
                    finished = max(chunks.count - 1, 0)
                }
                style = chunks.reduce(startStyle) { FontStyle.after($1, from: $0) }
            }
        }
        if let choices = conversation.choices, !choices.isEmpty, !result.isEmpty {
            result[result.count - 1].choices = choices
            result[result.count - 1].choiceTimeout = conversation.choiceTimeout
        }
        return result
    }

    /// Whether `date` falls in the quiet hours (App Settings > Time of Day), when the time signal isn't played
    func isQuietHour(_ date: Date) -> Bool { TimeOfDay.isQuiet(date, defaults: defaults) }

    /// The ghost's line for the user's birthday (Ghosts > Your Birthday), if today is the day and this ghost hasn't
    /// said it yet this year. Lines for the exact date (BTH4th's holiday birthdays) come first.
    func dueBirthdayLine(_ events: [String: [GhostConversation]], at date: Date, ghost: String, dictionary: GhostDictionary) -> GhostConversation? {
        let month = defaults?.integer(forKey: "userBirthdayMonth") ?? 0, day = defaults?.integer(forKey: "userBirthdayDay") ?? 0
        let today = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard month > 0, day > 0, today.month == month, today.day == day else { return nil }
        let mark = "\(today.year ?? 0)-\(ghost)"
        guard defaults?.string(forKey: WidgetPlayback.birthdayKey) != mark,
              let line = pick(events[String(format: "birthday.%02d%02d", month, day)], dictionary, at: date) ?? pick(events["birthday"], dictionary, at: date) else { return nil }
        defaults?.set(mark, forKey: WidgetPlayback.birthdayKey)
        return line
    }

    /// "yyyy-MM-dd-HH" for `date`, identifying one clock hour.
    func hourKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour], from: date)
        return String(format: "%04d-%02d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0)
    }
    
    /// The ghost's time-signal line for this hour, if one is due: the setting is on, the ghost has a line for the hour,
    /// it hasn't been played this hour, and it's still within 10 minutes of the hour (a late refresh shouldn't
    /// announce 9 o'clock at 9:40). A ghost on its engine is asked once an hour (OnHourTimeSignal).
    func dueHourlyLine(_ events: [String: [GhostConversation]], at date: Date, ghost: String, dictionary: GhostDictionary, engine: GhostEngineSession? = nil) -> GhostConversation? {
        guard TimeOfDay.signalsTheHour(defaults), !isQuietHour(date) else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        guard (c.minute ?? 0) < 10, defaults?.string(forKey: WidgetPlayback.key(WidgetPlayback.lastHourlyKey, ghost)) != hourKey(date) else { return nil }
        if let engine {
            let line = engine.timeSignal()
            // Nothing to say this hour: don't ask again until the next one
            if line == nil { defaults?.set(hourKey(date), forKey: WidgetPlayback.key(WidgetPlayback.lastHourlyKey, ghost)) }
            return line
        }
        return pick(events[String(format: "hour.%02d", c.hour ?? 0)], dictionary, at: date)
    }

    /// One of `lines` at random, out of those whose conditions hold (a ghost's own logic; GhostConversation.when)
    func pick(_ lines: [GhostConversation]?, _ dictionary: GhostDictionary, at date: Date) -> GhostConversation? {
        lines?.filter { dictionary.holds($0, date: date) }.randomElement()
    }
    
    /// Picks `topicsPerBatch` topics and lays out all their messages back to back. `opening` lines (a greeting or
    /// time signal) come first and count towards the topics. Each topic played is counted in `memory`.
    /// Topics whose conditions don't hold (GhostConversation.when) are passed over, and what the topics played do to the
    /// ghost's variables is kept in `memory`, so a later topic in the round already sees it.
    /// A ghost on its `engine` is asked for its random talk instead; its converted lines are only used if it has
    /// nothing at all to say.
    /// - Parameters:
    ///   - dictionary: the ghost's words, with its variables (`memory.variables`)
    ///   - spot: the tap the opening line reacts to, for its ${memory.touch}
    func makeBatch(opening: [GhostConversation] = [], ghost: String, dictionary: GhostDictionary, memory: inout GhostMemory, spot: String? = nil, now: Date = Date(), engine: GhostEngineSession? = nil) -> [WidgetFrame] {
        let store = GhostDialogueStore.shared
        // The engine's talks are asked for one at a time, since a question can end the round early
        var openings = opening[...]
        var askEngine = engine != nil
        var converted: ArraySlice<GhostConversation>? = nil
        let picking = dictionary
        func nextTopic() -> (topic: GhostConversation, checked: Bool)? {
            if let line = openings.popFirst() { return (line, true) }
            if askEngine {
                if let talk = engine?.talk() { return (talk, true) }
                askEngine = false
            }
            // A story the ghost said it would come back to (Satori's ＄次から（n）回目のトーク), when its turn comes
            if memory.variables.keys.contains(where: { $0.hasPrefix(GhostDictionary.followUpPrefix) }),
               let due = GhostDictionary.dueFollowUp(&memory.variables) {
                let events = GhostDictionary.loadEvents("events.json", ghostName: ghost, groupURL: GhostFactory.containerURL)
                var current = picking
                current.variables = memory.variables
                if let line = pick(events[GhostDictionary.followUpEvent + due], current, at: now) { return (line, true) }
            }
            if converted == nil { converted = store.conversations(for: ghost).shuffled()[...] }
            return converted?.popFirst().map { ($0, false) }
        }
        // Fills in ${entry} words / $(? ...) picks, freshly each time a topic is used
        var dictionary = dictionary
        let userName = GhostDictionary.userName(ghostName: ghost, groupURL: GhostFactory.containerURL)
        var batch = [WidgetFrame]()
        var used = 0
        while used < WidgetPlayback.topicsPerBatch, let (topic, checked) = nextTopic() {
            // A ghost on its engine that has said something: a shorter round rather than converted lines mixed in
            if !checked && engine != nil && !batch.isEmpty { break }
            // Openings and engine talk were picked knowing the conditions; the rest are checked against the variables as they are now
            if !checked && !dictionary.holds(topic, date: now) { continue }
            // Counted before it's filled in, so "conversation number ${memory.talks}" includes this one
            memory.topics += 1
            dictionary.memory = memory.words(on: now, spot: used == 0 && !opening.isEmpty ? spot : nil)
            dictionary.variables = memory.variables
            let f = frames(for: dictionary.play(topic, userName: userName, date: now), ghost: ghost)
            memory.variables = dictionary.variables
            if f.isEmpty { memory.topics -= 1; continue }
            batch += f
            used += 1
            // A question ends the round, so its choices stay up until one is tapped (or the next round starts)
            if f.last?.choices != nil { break }
        }
        if batch.isEmpty {
            batch = [WidgetFrame(textA: "...", textB: "", surfaceA: "surface0", surfaceB: "surface10", showCharB: true, duration: 5)]
        }
        // Both characters stay on screen, except that B waits off screen until his first line
        var bPresent = defaults?.bool(forKey: WidgetPlayback.key(WidgetPlayback.charBEnteredKey, ghost)) ?? false
        for i in batch.indices {
            if batch[i].showCharB { bPresent = true }
            batch[i].charBVisible = bPresent
        }
        if bPresent { defaults?.set(true, forKey: WidgetPlayback.key(WidgetPlayback.charBEnteredKey, ghost)) }
        return batch
    }

    func loadBatch(ghost: String) -> [WidgetFrame] {
        guard let data = defaults?.data(forKey: WidgetPlayback.key(WidgetPlayback.batchKey, ghost)),
              let batch = try? JSONDecoder().decode([WidgetFrame].self, from: data) else { return [] }
        return batch
    }

    func saveBatch(_ batch: [WidgetFrame], start: Date, ghost: String) {
        if let data = try? JSONEncoder().encode(batch) { defaults?.set(data, forKey: WidgetPlayback.key(WidgetPlayback.batchKey, ghost)) }
        defaults?.set(start, forKey: WidgetPlayback.key(WidgetPlayback.batchStartKey, ghost))
    }

    /// - Parameter followsApp: the widget shows the app's ghost (none chosen in Edit Widget), so the ghost can hand over
    ///   to another (\![change,ghost])
    func makeTimeline(ghost: String, followsApp: Bool = true) -> Timeline<GhostEntry> {
        let now = Date()
        // The app has this ghost on its stage (Stage_Plan.md S2): hold what's on screen without loading the engine,
        // and look again when the lease runs out. Taps and choices made meanwhile wait for then.
        if let until = GhostEngineSession.leaseExpiry(ghost, defaults: defaults, now: now) {
            return heldTimeline(ghost: ghost, until: until, now: now)
        }
        let topicPause = (defaults?.object(forKey: "topicFrequency") as? Double ?? 60.0) * 60.0
        let tapped = defaults?.bool(forKey: WidgetPlayback.key(WidgetPlayback.advanceKey, ghost)) ?? false
        defaults?.removeObject(forKey: WidgetPlayback.key(WidgetPlayback.advanceKey, ghost))

        var batch = loadBatch(ghost: ghost)
        var start = defaults?.object(forKey: WidgetPlayback.key(WidgetPlayback.batchStartKey, ghost)) as? Date ?? now
        var index = batch.count  // past the end = make a new batch
        // Nothing saved = a fresh conversation (first run, Apply, ghost change): open with a greeting for the hour
        let fresh = batch.isEmpty
        let groupURL = GhostFactory.containerURL
        let events = GhostDictionary.loadEvents("events.json", ghostName: ghost, groupURL: groupURL)
        // What the ghost remembers (GhostMemory): taps are counted here, topics as they're played, and its own
        // variables, which decide between lines that depend on them
        var memory = GhostMemory.load(ghost, defaults: defaults, now: now)
        var dictionary = GhostDictionary.load(ghostName: ghost, groupURL: groupURL)
        dictionary.variables = memory.variables
        dictionary.memory = memory.words(on: now)
        // A ghost on its own engine (GhostEngineSession) is loaded when a line is first needed and closed at the end
        let engine = GhostEngineSession.isActive(ghost, defaults: defaults) ? GhostEngineSession(ghost: ghost, defaults: defaults) : nil
        defer { engine?.close() }
        let hourlyLine = fresh ? nil : dueHourlyLine(events, at: now, ghost: ghost, dictionary: dictionary, engine: engine)
        // A choice was tapped: what it leads to (the engine's choices carry what the engine needs; see SakuraScript)
        var choiceLine: GhostConversation? = nil
        if let id = defaults?.string(forKey: WidgetPlayback.key(WidgetPlayback.choiceKey, ghost)) {
            defaults?.removeObject(forKey: WidgetPlayback.key(WidgetPlayback.choiceKey, ghost))
            if id.contains(SakuraScript.choiceSeparator) {
                choiceLine = engine?.answer(id)
            } else {
                choiceLine = pick(GhostDictionary.loadEvents("choices.json", ghostName: ghost, groupURL: groupURL)[id], dictionary, at: now)
            }
        }
        // A character was tapped: its reaction for that part, else for the character as a whole. The engine gets the
        // part's name as the shell writes it ("Head"); converted reactions are stored lowercased.
        var touchLine: GhostConversation? = nil
        var touchSpot: String? = nil
        if let tapped = defaults?.string(forKey: WidgetPlayback.key(WidgetPlayback.touchKey, ghost)) {
            defaults?.removeObject(forKey: WidgetPlayback.key(WidgetPlayback.touchKey, ghost))
            let touch = tapped.lowercased()
            _ = memory.touched(touch)
            touchSpot = touch
            dictionary.memory = memory.words(on: now, spot: touch)
            let reactions = GhostDictionary.loadEvents("touch.json", ghostName: ghost, groupURL: groupURL)
            let character = touch.split(separator: ".").first.map(String.init) ?? touch
            touchLine = engine?.reaction(to: tapped)
                ?? pick(reactions["touch.\(touch)"], dictionary, at: now) ?? pick(reactions["touch.\(character)"], dictionary, at: now)
        }

        // A timer the ghost set (\![timerraise]) is due: what it says then opens a new round, as a tap's reaction does
        let timerLine = choiceLine == nil && touchLine == nil ? engine?.raiseDueTimer(now: now) : nil
        if timerLine != nil { touchLine = timerLine }

        // The round ended on a question with its own timeout (\![set,choicetimeout]): past it, the ghost is told
        // (OnChoiceTimeout) and a new round starts. With \* (no timeout) the question stays until it's answered.
        var timeoutLine: GhostConversation? = nil
        var holdQuestion = false
        if let last = batch.last, last.choices?.isEmpty == false, let wait = last.choiceTimeout, choiceLine == nil {
            let shown = start.addingTimeInterval(batch.dropLast().reduce(0.0) { $0 + $1.duration })
            if wait == 0 { holdQuestion = now >= shown }
            else if now >= shown.addingTimeInterval(wait) { timeoutLine = engine?.choiceTimedOut() ?? GhostConversation(charA_text: "", charA_surface: last.surfaceA, charB_text: "", charB_surface: last.surfaceB) }
        }

        if !batch.isEmpty {
            // offsets[i] = seconds from batch start until message i appears; offsets.last = batch length
            let offsets = batch.reduce(into: [0.0]) { $0.append($0.last! + $1.duration) }
            let elapsed = now.timeIntervalSince(start)
            // Message on screen right now (the last one if the batch has finished playing)
            let current = (offsets.dropLast().lastIndex { $0 <= elapsed }) ?? 0
            if holdQuestion {
                // Waiting for an answer: taps and the time signal don't move it on
                index = batch.count - 1
            } else if timeoutLine != nil {
                index = batch.count
            } else if tapped {
                index = current + 1
            } else if elapsed < offsets.last! + topicPause {
                // Reloaded for some other reason (app opened, etc.): carry on where we were
                index = current
            }
            // Otherwise the hold after the batch is over: fall through to a new batch
            // A reaction or time signal is due: interrupt whatever is playing and start a new batch with it
            if touchLine != nil || (hourlyLine != nil && !holdQuestion) || choiceLine != nil { index = batch.count }
            if index < batch.count && tapped {
                // Re-anchor so the next message starts now and the rest follow at their usual pace
                start = now.addingTimeInterval(-offsets[index])
            }
        }

        if index >= batch.count {
            // A new round: first what the ghost asked for last round (\![change,shell] / \![change,ghost])
            if let change = defaults?.dictionary(forKey: GhostEngineSession.changeKey(ghost)) as? [String: String] {
                defaults?.removeObject(forKey: GhostEngineSession.changeKey(ghost))
                if let shell = change["shell"], let g = groupURL,
                   FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(ghost)/shells/\(shell)").path) {
                    var map = defaults?.dictionary(forKey: "ghostShellMap") as? [String: String] ?? [:]
                    map[ghost] = shell
                    defaults?.set(map, forKey: "ghostShellMap")
                }
                if followsApp, let other = change["ghost"].map(GhostFactory.normalize), other != ghost, GhostFactory.isInstalled(other) {
                    // The app's ghost becomes the other one, as SSP switches ghosts; it starts its own round
                    memory.save(ghost, defaults: defaults)
                    defaults?.set(other, forKey: "activeGhost")
                    engine?.close()
                    return makeTimeline(ghost: other, followsApp: true)
                }
            }
            var opening = [GhostConversation]()
            if let line = choiceLine ?? touchLine {
                opening.append(line)
            } else if let line = timeoutLine {
                // An empty line (a ghost without an answer, or no engine): just a new round
                if !line.orderedTurns.allSatisfy({ SakuraScript.visibleText($0.text).isEmpty }) { opening.append(line) }
            } else if let line = dueBirthdayLine(events, at: now, ghost: ghost, dictionary: dictionary) {
                // On the user's birthday the first new round opens with it, instead of a greeting or time signal
                opening.append(line)
                defaults?.set(hourKey(now), forKey: WidgetPlayback.key(WidgetPlayback.lastHourlyKey, ghost))
            } else if fresh {
                let day = Calendar.current.dateComponents([.month, .day, .hour], from: now)
                let firstBootKey = WidgetPlayback.key(WidgetPlayback.firstBootKey, ghost)
                let firstBoot = !(defaults?.bool(forKey: firstBootKey) ?? false)
                if let engine, TimeOfDay.greets(defaults) || firstBoot {
                    // On its engine the ghost greets in its own way (OnFirstBoot the first time, else OnBoot)
                    if let greeting = engine.greeting(firstTime: firstBoot) { opening.append(greeting) }
                    defaults?.set(true, forKey: firstBootKey)
                } else if firstBoot, let intro = pick(events["firstboot"], dictionary, at: now) {
                    // The first time this ghost is on a widget: its introduction instead of a greeting
                    opening.append(intro)
                    defaults?.set(true, forKey: firstBootKey)
                } else if TimeOfDay.greets(defaults),
                   let greeting = pick(events[String(format: "date.%02d%02d", day.month ?? 0, day.day ?? 0)], dictionary, at: now)
                                   ?? pick(events[String(format: "greeting.%02d", day.hour ?? 0)], dictionary, at: now) {
                    // A greeting for today's date (New Year, holidays) if the ghost has one, else one for the hour
                    opening.append(greeting)
                }
                // Starting fresh counts as this hour's talk, so the time signal doesn't follow straight after
                defaults?.set(hourKey(now), forKey: WidgetPlayback.key(WidgetPlayback.lastHourlyKey, ghost))
            } else if let line = hourlyLine {
                opening.append(line)
                defaults?.set(hourKey(now), forKey: WidgetPlayback.key(WidgetPlayback.lastHourlyKey, ghost))
            }
            // The opening is the tap reaction only when no choice took its place
            batch = makeBatch(opening: opening, ghost: ghost, dictionary: dictionary, memory: &memory, spot: choiceLine == nil ? touchSpot : nil, now: now, engine: engine)
            index = 0
            start = now
        }
        saveBatch(batch, start: start, ghost: ghost)
        memory.save(ghost, defaults: defaults)

        var entries = [GhostEntry]()
        var logged = [LoggedLine]()
        var offset = batch[..<index].reduce(0.0) { $0 + $1.duration }
        for i in index ..< batch.count {
            let f = batch[i]
            // The current message is shown immediately; later ones at their scheduled time
            let date = i == index ? now : start.addingTimeInterval(offset)
            var convo = GhostConversation(charA_text: f.textA, charA_surface: f.surfaceA, charB_text: f.textB, charB_surface: f.surfaceB)
            convo.choices = f.choices
            entries.append(GhostEntry(date: date, conversation: convo, showCharB: f.showCharB, charBVisible: f.charBVisible, ghost: ghost, third: f.third))
            if let speaker = f.speaker {
                logged.append(LoggedLine(date: date, ghost: ghost, speaker: speaker, text: FontStyle.plain(SakuraScript.balloon(in: f.spokenText).text)))
            }
            offset += f.duration
        }
        ConversationLog.record(logged, ghost: ghost, now: now)

        // After the last message, hold until the Topic Turn interval has passed, then start new topics.
        // If the ghost has time-signal lines, also refresh at the top of the next hour to play one
        // (at most one extra refresh an hour, well within WidgetKit's daily budget).
        let batchEnd = start.addingTimeInterval(offset)
        var nextRefresh = batchEnd.addingTimeInterval(topicPause)
        // A timer the ghost set: look again when it's due
        if engine != nil, let due = GhostEngineSession.nextTimer(ghost, defaults: defaults) {
            nextRefresh = min(nextRefresh, max(due, now.addingTimeInterval(GhostEngineSession.shortestTimer)))
        }
        // A question with its own timeout: look again when it runs out (as near as WidgetKit allows)
        if let last = batch.last, last.choices?.isEmpty == false, let wait = last.choiceTimeout, wait > 0 {
            nextRefresh = min(nextRefresh, batchEnd.addingTimeInterval(-last.duration + wait))
        }
        if defaults?.object(forKey: "hourlyTalk") as? Bool ?? true, events.keys.contains(where: { $0.hasPrefix("hour.") }),
           let nextHour = Calendar.current.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime),
           !isQuietHour(nextHour) {
            nextRefresh = min(nextRefresh, nextHour)
        }
        return Timeline(entries: GhostEntry.lit(entries, until: nextRefresh, defaults: defaults), policy: .after(nextRefresh))
    }
}
