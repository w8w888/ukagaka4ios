import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// What ghosts remember between conversations (GhostMemory) and the ${memory.…} words their lines use
@MainActor
struct MemoryTests {
    let calendar = Calendar(identifier: .gregorian)

    func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))!
    }

    @Test func daysCountFromTheDayTheyMet() {
        let memory = GhostMemory(firstMet: date(13, 23))
        #expect(memory.day(on: date(13, 23), calendar: calendar) == 1)
        // Just past midnight is the next day, however few hours it's been
        #expect(memory.day(on: date(14, 0), calendar: calendar) == 2)
        #expect(memory.day(on: date(20, 12), calendar: calendar) == 8)
    }

    @Test func tapsAreCountedPerSpot() {
        var memory = GhostMemory(firstMet: date(13, 9))
        #expect(memory.touched("1.head") == 1)
        #expect(memory.touched("1.head") == 2)
        #expect(memory.touched("0") == 1)
        #expect(memory.totalTouches == 3)
        let words = memory.words(on: date(13, 9), spot: "1.head")
        #expect(words["memory.touch"] == "2" && words["memory.touches"] == "3" && words["memory.days"] == "1")
        // Outside a tap reaction there's no "this spot"
        #expect(memory.words(on: date(13, 9))["memory.touch"] == nil)
    }

    @Test func remembersUntilToldToForget() throws {
        let suite = "memory-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Nothing saved: met now
        #expect(GhostMemory.load("Mayura", defaults: defaults, now: date(13, 9)).firstMet == date(13, 9))
        var memory = GhostMemory(firstMet: date(1, 9), topics: 12)
        _ = memory.touched("0.head")
        memory.save("Mayura", defaults: defaults)
        #expect(GhostMemory.load("Mayura", defaults: defaults, now: date(13, 9)) == memory)
        // Each ghost has its own
        #expect(GhostMemory.load("Nini-tan", defaults: defaults, now: date(13, 9)).topics == 0)
        GhostMemory.forget("Mayura", defaults: defaults)
        #expect(GhostMemory.load("Mayura", defaults: defaults, now: date(13, 9)).topics == 0)
    }

    @Test func linesFillInWhatTheGhostRemembers() {
        var dictionary = GhostDictionary(entries: ["memory.days": ["ghost's own"], "pat": ["pat"]])
        dictionary.memory = ["memory.days": "4", "memory.touch": "12"]
        #expect(dictionary.expand("Day ${memory.days}. ${pat} number ${memory.touch}.", userName: "", random: false) == "Day 4. pat number 12.")
        // A memory word the ghost doesn't have yet is left empty, like any unknown word
        #expect(dictionary.expand("[${memory.talks}]", userName: "", random: false) == "[]")
    }

    @Test func memoryWordsSurviveImport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("memory-ghost-\(UUID().uuidString)")
        let master = root.appendingPathComponent("ghost/master")
        try FileManager.default.createDirectory(at: master, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let dict = """
        Character1Doubleclick.Head : (
        \t\\1\\s[11]That's pat number ${memory.touch}.\\e
        )
        sentence : (
        \t\\0\\s[0]Day ${memory.days}.\\1\\s[10]Forever!\\e
        )
        """
        try Data(dict.utf8).write(to: master.appendingPathComponent("dict.txt"))
        let ghost = try GhostImporter().processDialogues(in: root)
        #expect(ghost.touch["touch.1.head"]?.first?.charB_text == "[SURF:surface11]That's pat number ${memory.touch}.")
        #expect(ghost.dialogues.first?.charA_text == "[SURF:surface0]Day ${memory.days}.")
    }
}
