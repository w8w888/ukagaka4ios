import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// Recording what the widget shows, with several widgets showing different ghosts
@MainActor
struct ConversationLogTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func line(_ seconds: Double, _ ghost: String, _ text: String, speaker: Int = 0) -> LoggedLine {
        LoggedLine(date: t0.addingTimeInterval(seconds), ghost: ghost, speaker: speaker, text: text)
    }
    func summary(_ log: [LoggedLine]) -> [String] { log.map { "\(Int($0.date.timeIntervalSince(t0)))\($0.ghost):\($0.text)" } }

    @Test func newTimelineReplacesOnlyItsOwnGhostsUpcomingLines() {
        var log = ConversationLog.merged([], upcoming: [line(0, "A", "a1"), line(10, "A", "a2"), line(20, "A", "a3")], ghost: "A", now: t0)
        log = ConversationLog.merged(log, upcoming: [line(5, "B", "b1"), line(15, "B", "b2")], ghost: "B", now: t0.addingTimeInterval(5))
        // Ghost A's widget reloads at 12: its a3 (still to come) is replaced; B's b2 is kept
        log = ConversationLog.merged(log, upcoming: [line(12, "A", "a2"), line(30, "A", "a4")], ghost: "A", now: t0.addingTimeInterval(12))
        #expect(summary(log) == ["0A:a1", "5B:b1", "10A:a2", "15B:b2", "30A:a4"])
    }

    @Test func lineOnScreenIsntLoggedTwice() {
        let log = ConversationLog.merged([line(0, "A", "hello")], upcoming: [line(5, "A", "hello"), line(9, "A", "next")], ghost: "A", now: t0.addingTimeInterval(5))
        #expect(summary(log) == ["0A:hello", "9A:next"])
    }

    @Test func sameTextFromTheOtherCharacterIsLogged() {
        let log = ConversationLog.merged([line(0, "A", "hi", speaker: 0)], upcoming: [line(5, "A", "hi", speaker: 1)], ghost: "A", now: t0.addingTimeInterval(5))
        #expect(log.count == 2)
    }

    @Test func logStaysInTimeOrder() {
        let log = ConversationLog.merged([line(10, "B", "late")], upcoming: [line(5, "A", "early")], ghost: "A", now: t0)
        #expect(summary(log) == ["5A:early", "10B:late"])
    }
}
