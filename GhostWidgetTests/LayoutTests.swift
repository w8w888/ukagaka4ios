import Testing
import Foundation
import CoreGraphics
@testable import Ukagaka_Ghost_Widget

/// Per-ghost layouts, the settings model they're edited in, and where things go on the widget
@MainActor
struct LayoutTests {
    @Test func defaultLayoutHasEveryKey() {
        #expect(Set(GhostLayout.defaults.keys) == Set(GhostLayout.keys))
        #expect(GhostLayout.keys.count == Set(GhostLayout.keys).count, "a key is listed twice")
    }

    @Test func settingsModelSavesExactlyTheLayoutKeys() {
        #expect(Set(LayoutSettings.keys) == Set(GhostLayout.keys))
        #expect(Set(LayoutSettings().dictionary.keys) == Set(GhostLayout.keys))
    }

    @Test func settingsModelStartsAtTheDefaults() {
        // Colours aside (they're compared as text in the app), the app's starting values are the shared defaults
        let start = LayoutSettings().dictionary
        for (key, value) in GhostLayout.defaults where !key.lowercased().contains("color") {
            #expect("\(start[key]!)" == "\(value)", "\(key)")
        }
    }

    @Test func applyingASavedLayoutTakesOnlyWhatItHas() {
        var settings = LayoutSettings()
        settings.apply(["charAx": 42.0, "activeBalloonB": "wiz", "showTailA": false, "unknownKey": 1.0])
        #expect(settings.charAx == 42)
        #expect(settings.activeBalloonB == "wiz")
        #expect(settings.showTailA == false)
        #expect(settings.charBx == LayoutSettings().charBx)
    }

    @Test func layoutRoundTrips() {
        var settings = LayoutSettings()
        settings.bubbleBy = 12; settings.menuPosition = "center"; settings.balloonFixedB = false
        var copy = LayoutSettings()
        copy.apply(settings.dictionary)
        #expect(copy.bubbleBy == 12 && copy.menuPosition == "center" && copy.balloonFixedB == false)
    }

    @Test func ghostWithoutBalloonStartsFromDefaults() {
        let layout = GhostLayout.starting(for: "A Ghost With No Package Balloon", defaults: nil)
        #expect(layout["activeBalloonA"] as? String == "None")
        #expect(layout["bubbleBy"] as? Double == 156)
    }

    @Test func popularGhostsStartInTheirOwnLayout() throws {
        let store = try #require(UserDefaults(suiteName: "layout-test-\(UUID().uuidString)"))
        // Emily has no widget_layout.json: she gets the built-in one, complete (defaults underneath)
        let emily = try #require(GhostLayout.load("Emily-Phase4", defaults: store))
        #expect(emily["charAScale"] as? Double == 0.68)
        #expect(Set(emily.keys) == Set(GhostLayout.keys))
        // Every built-in layout uses only known keys
        for (ghost, layout) in GhostLayout.builtIn {
            #expect(Set(layout.keys).isSubset(of: Set(GhostLayout.keys)), "\(ghost)")
        }
        // A package's own layout wins, and the user's saved one wins over both
        store.set(["charAScale": 0.5], forKey: GhostLayout.defaultStorageKey("Emily-Phase4"))
        #expect(GhostLayout.load("Emily-Phase4", defaults: store)?["charAScale"] as? Double == 0.5)
        GhostLayout.save(["charAScale": 0.9], for: "Emily-Phase4", defaults: store)
        #expect(GhostLayout.load("Emily-Phase4", defaults: store)?["charAScale"] as? Double == 0.9)
        // A ghost nobody made one for still has none
        #expect(GhostLayout.load("A Ghost With No Layout", defaults: store) == nil)
    }

    @Test func choiceMenuStaysOnTheWidget() {
        let widget = CGSize(width: 338, height: 354), menu = CGSize(width: 200, height: 100)
        for offset in [CGSize(width: -1000, height: -1000), CGSize(width: 1000, height: 1000), .zero] {
            let c = ChoiceMenuLayout.center(anchor: CGPoint(x: 100, y: 300), offset: offset, menu: menu, widget: widget)
            #expect(c.x - menu.width / 2 >= 0 && c.x + menu.width / 2 <= widget.width)
            #expect(c.y - menu.height / 2 >= 0 && c.y + menu.height / 2 <= widget.height)
        }
    }

    @Test func choiceMenuGrowsWithItsChoices() {
        let one = ChoiceMenuLayout.size(choices: 1, fontSize: 12, width: 200)
        let three = ChoiceMenuLayout.size(choices: 3, fontSize: 12, width: 200)
        #expect(three.height > one.height * 2)
        #expect(one.width == 200)
    }

    @Test func largeWidgetSizes() {
        // From Apple's published sizes (iPhone portrait, and iPad, where the large widget is square)
        #expect(PreviewWidget.largeWidgetSize(screen: CGSize(width: 393, height: 852)) == CGSize(width: 338, height: 354))
        #expect(PreviewWidget.largeWidgetSize(screen: CGSize(width: 852, height: 393)) == CGSize(width: 338, height: 354))
        #expect(PreviewWidget.largeWidgetSize(screen: CGSize(width: 834, height: 1194)) == CGSize(width: 342, height: 342))
        #expect(PreviewWidget.largeWidgetSize(screen: CGSize(width: 1366, height: 1024)) == CGSize(width: 378.5, height: 378.5))
        // A screen not in the list scales the closest smaller iPhone
        let unknown = PreviewWidget.largeWidgetSize(screen: CGSize(width: 400, height: 870))
        #expect(unknown.width > 338 && unknown.width < 364)
    }
}
