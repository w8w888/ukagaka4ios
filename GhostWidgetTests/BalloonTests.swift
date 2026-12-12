import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// Splitting long lines into balloon-sized pages, and keeping text readable
@MainActor
struct BalloonTests {
    let box = BalloonLayout.TextBox(width: 120, height: 60, fontSize: 12)

    @Test func shortLineIsOnePage() {
        #expect(BalloonLayout.pages("Hi there.", in: box) == ["Hi there."])
    }

    @Test func emptyLineIsOneEmptyPage() {
        #expect(BalloonLayout.pages("", in: box) == [""])
    }

    @Test func longEnglishSplitsBetweenWordsWithoutLosingAny() {
        let text = Array(repeating: "The beaver builds a dam across the river.", count: 6).joined(separator: " ")
        let pages = BalloonLayout.pages(text, in: box)
        #expect(pages.count > 1)
        #expect(pages.joined(separator: " ") == text)
        let words = Set(text.split(separator: " ").map(String.init))
        for page in pages {
            for word in page.split(separator: " ") { #expect(words.contains(String(word)), "\(word) was cut") }
        }
    }

    @Test func longJapaneseSplitsWithoutLosingAny() {
        let text = String(repeating: "今日はいい天気ですね。", count: 10)
        let pages = BalloonLayout.pages(text, in: box)
        #expect(pages.count > 1)
        #expect(pages.joined() == text)
        // A page doesn't start with closing punctuation
        for page in pages.dropFirst() { #expect(!BalloonLayout.closingPunctuation.contains(page.first!)) }
    }

    @Test func pageCapLimitsCharacters() {
        let text = String(repeating: "あ", count: 50)
        let pages = BalloonLayout.pages(text, in: BalloonLayout.TextBox(width: 1000, height: 1000, fontSize: 12), cap: 20)
        #expect(pages.allSatisfy { $0.count <= 20 })
        #expect(pages.joined() == text)
    }

    @Test func contrast() {
        #expect(abs(BalloonColors.contrast(0, 1) - 21) < 0.001)
        #expect(BalloonColors.luminance("#FFFFFF") == 1)
        #expect(BalloonColors.luminance("#000000") == 0)
        #expect(BalloonColors.luminance("nope") == nil)
    }

    @Test func unreadableTextSwitchesToBlackOrWhite() {
        #expect(BalloonColors.readableTextHex("#FFFFFF", on: "#FFFFFF") == "#000000")
        #expect(BalloonColors.readableTextHex("#000000", on: "#101010") == "#FFFFFF")
        // Readable text is kept
        #expect(BalloonColors.readableTextHex("#4A2E1A", on: "#FFF6E5") == "#4A2E1A")
    }
}
