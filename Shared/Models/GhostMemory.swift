import Foundation

/// What a ghost remembers between conversations: the day it met the user, how many topics it has talked through, and
/// how often each spot on its characters has been tapped. Kept per ghost in the App Group by the widget, and offered
/// to the ghost's lines as words (see `words`), so a line like "That's pat number ${memory.touch}." counts.
/// It also keeps the ghost's own variables, which its lines set ([SET:]/[CALC:] markers) and test (`when`).
/// Apply and Reset to Defaults keep it; deleting the ghost or Ghosts > Forget clears it.
struct GhostMemory: Codable, Equatable {
    /// When the ghost first talked on a widget
    var firstMet: Date
    /// Topics played so far (each round plays up to 3)
    var topics = 0
    /// Taps per spot, keyed like touch reactions: "C.part" for a hit region on Character C, "C" for anywhere on C
    var touches: [String: Int] = [:]
    /// The ghost's own variables (Kawari $(set ...), Satori ＄name), as the ghost last set them
    var variables: [String: String] = [:]

    init(firstMet: Date, topics: Int = 0, touches: [String: Int] = [:], variables: [String: String] = [:]) {
        self.firstMet = firstMet
        self.topics = topics
        self.touches = touches
        self.variables = variables
    }

    // Memories saved before a field existed still load
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstMet = try c.decode(Date.self, forKey: .firstMet)
        topics = try c.decodeIfPresent(Int.self, forKey: .topics) ?? 0
        touches = try c.decodeIfPresent([String: Int].self, forKey: .touches) ?? [:]
        variables = try c.decodeIfPresent([String: String].self, forKey: .variables) ?? [:]
    }

    static func key(_ ghost: String) -> String { "ghostMemory.\(GhostFactory.normalize(ghost))" }

    /// The ghost's memory, or a fresh one (met `now`) if it has none yet
    static func load(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, now: Date = Date()) -> GhostMemory {
        guard let data = defaults?.data(forKey: key(ghost)),
              let memory = try? JSONDecoder().decode(GhostMemory.self, from: data) else { return GhostMemory(firstMet: now) }
        return memory
    }

    func save(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults?.set(data, forKey: Self.key(ghost)) }
    }

    static func forget(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        defaults?.removeObject(forKey: key(ghost))
    }

    /// Counts a tap on `spot` ("C.part" or "C") and returns how many times that spot has now been tapped
    mutating func touched(_ spot: String) -> Int {
        touches[spot, default: 0] += 1
        return touches[spot] ?? 0
    }

    /// Which day of knowing the user `date` is: 1 on the day they met, 2 the day after, ...
    func day(on date: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: firstMet), to: calendar.startOfDay(for: date)).day ?? 0
        return max(days, 0) + 1
    }

    /// Taps on all of the ghost's characters
    var totalTouches: Int { touches.values.reduce(0, +) }

    /// The words a line can use, as ${name}:
    ///   memory.days     which day of knowing the user it is (1 on the first day)
    ///   memory.talks    topics talked through so far, this one included
    ///   memory.touches  taps on the ghost's characters so far
    ///   memory.touch    in a tap reaction, how many times that spot has been tapped, this tap included
    /// - Parameter spot: the tap being reacted to, if any
    func words(on date: Date, spot: String? = nil) -> [String: String] {
        var words = ["memory.days": String(day(on: date)), "memory.talks": String(topics), "memory.touches": String(totalTouches)]
        if let spot { words["memory.touch"] = String(touches[spot] ?? 0) }
        return words
    }
}
