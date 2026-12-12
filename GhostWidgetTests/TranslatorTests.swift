import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// The translator's bookkeeping (the translating itself needs Apple's on-device translation, on a device)
@MainActor
struct TranslatorTests {
    @Test func pendingPiecesAreJapaneseUncachedAndUnique() {
        let texts = ["[SURF:surface0]こんにちは。[PAGE]元気？", "こんにちは。", "OK!", "[SURF:surface5]もう訳した"]
        let pending = GhostTranslator.pendingPieces(of: texts, cache: ["もう訳した": "Already done"])
        #expect(pending == ["こんにちは。", "元気？"])
    }

    @Test func progressIsSharedOutByWork() {
        let ranges = GhostTranslator.progressRanges(for: [30, 10, 60], upTo: 0.9)
        #expect(ranges.count == 3)
        #expect(ranges[0].lowerBound == 0)
        #expect(abs(ranges[0].upperBound - 0.27) < 0.0001)
        #expect(ranges[1].lowerBound == ranges[0].upperBound && ranges[2].lowerBound == ranges[1].upperBound)
        #expect(abs(ranges[2].upperBound - 0.9) < 0.0001)
        // Nothing to do still gives valid ranges
        #expect(GhostTranslator.progressRanges(for: [0, 0], upTo: 0.9).allSatisfy { $0.lowerBound == 0 && $0.upperBound == 0 })
    }

    @Test func resumingStartsTheBarAtWhatsDone() {
        #expect(GhostTranslator.doneFraction(all: 200, pending: 50) == 0.75)
        #expect(GhostTranslator.doneFraction(all: 0, pending: 0) == 0)
        let ranges = GhostTranslator.progressRanges(for: [10, 30], from: 0.5, upTo: 0.9)
        #expect(abs(ranges[0].lowerBound - 0.5) < 1e-9 && abs(ranges[0].upperBound - 0.6) < 1e-9 && abs(ranges[1].upperBound - 0.9) < 1e-9)
    }

    @Test func theCacheIsMergedAndAnUnreadableOneIsKept() throws {
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: group) }
        #expect(TranslationCache.load(group).isEmpty)
        try TranslationCache.merge(["あ": "a", "い": "i"], into: group)
        // Another writer's entries stay; new ones win
        let merged = try TranslationCache.merge(["い": "ee", "う": "u"], into: group)
        #expect(merged == ["あ": "a", "い": "ee", "う": "u"])
        #expect(TranslationCache.load(group) == merged)
        // Half a file (a write cut short by an older version): set aside, not overwritten
        let file = TranslationCache.url(group)
        try Data(#"{"あ":"a","い":"#.utf8).write(to: file)
        #expect(TranslationCache.load(group).isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.appendingPathExtension("unreadable").path))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func fillInCodesComeBackHoweverTheyreSpaced() {
        #expect(GhostTranslator.restorePlaceholders("I like XQ1 and xq 2.", ["${fruit}", "%keroname"]) == "I like ${fruit} and %keroname.")
        // A code lost in translation: the line needs its fallback
        #expect(GhostTranslator.restorePlaceholders("I like it.", ["${fruit}"]) == nil)
    }

    @Test func translatedPiecesAreSwappedInAroundMarkers() {
        let cache = ["こんにちは。": "Hello.", "元気？": "How are you?"]
        #expect(GhostTranslator.rebuild("[SURF:surface0]こんにちは。[PAGE]元気？", with: cache) == "[SURF:surface0]Hello.[PAGE]How are you?")
        // Not translated yet: stays Japanese
        #expect(GhostTranslator.rebuild("まだ", with: cache) == "まだ")
    }

    @Test func standInNameBecomesTheUsersName() {
        let piece = "ロバートさん、こんにちは。"
        #expect(GhostTranslator.rebuild(piece, with: [piece: "Hello, Mr. Robert."]) == "Hello, %username.")
        // If the name got lost, the piece stays Japanese rather than dropping it
        #expect(GhostTranslator.rebuild(piece, with: [piece: "Hello."]) == "%usernameさん、こんにちは。")
    }

    @Test func englishCheck() {
        #expect(GhostTranslator.looksEnglish("The beaver built a dam across the river this morning."))
        #expect(!GhostTranslator.looksEnglish("これは日本語のままです"))
        #expect(GhostTranslator.looksEnglish("Kero"))
    }
}
