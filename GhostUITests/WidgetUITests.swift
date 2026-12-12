import XCTest

/// The widget as it really shows on the home screen (on a simulator only: on the iPhone it would rearrange the user's
/// home screen). Uses the widget already there, else puts one there through the home screen's Edit > Add Widget, then
/// takes screenshots of it as it shows and a little later, after its timeline has moved on.
final class WidgetUITests: XCTestCase {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// The widget alone (cropped to it)
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: widget.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// What the home screen shows, for working out what went wrong
    func tree(_ name: String) {
        let attachment = XCTAttachment(string: springboard.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The widget (an app's icon has the same label, but no value)
    var widget: XCUIElement {
        springboard.icons.matching(NSPredicate(format: "label == 'Ukagaka Widget' AND value == 'Widget'")).firstMatch
    }

    /// Whether the widget is on the page showing (if only partly in view)
    var widgetOnThisPage: Bool {
        guard widget.exists else { return false }
        let frame = widget.frame, screen = springboard.frame
        return frame.minX >= screen.minX - 1 && frame.maxX <= screen.maxX + 1 && frame.intersects(screen)
    }

    /// Pages through the home screen until the widget shows; false if it isn't on any page
    func findWidget() -> Bool {
        // The home screen takes a moment to list its widgets after coming back to it
        _ = widget.waitForExistence(timeout: 10)
        for left in [true, false] {
            for _ in 0..<6 {
                if widgetOnThisPage { return true }
                if left { springboard.swipeLeft() } else { springboard.swipeRight() }
                sleep(1)
            }
        }
        return widgetOnThisPage
    }

    /// Edit > Add Widget, the app in the gallery, the large size, Add Widget
    func addWidget() {
        // Pressed on an empty spot the home screen goes straight into editing; on an app or a widget, its menu offers
        // Edit Home Screen
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.5)
        let editHome = springboard.buttons["Edit Home Screen"]
        if editHome.waitForExistence(timeout: 3) { editHome.tap() }
        tree("editing")
        let edit = springboard.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5)); edit.tap()
        let add = springboard.buttons["Add Widget"]
        XCTAssertTrue(add.waitForExistence(timeout: 5)); add.tap()
        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("Ukagaka")
        sleep(2)
        tree("gallery")
        let result = springboard.cells.containing(NSPredicate(format: "label CONTAINS 'Ukagaka'")).firstMatch
        let entry = result.exists ? result : springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Ukagaka'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        sleep(2)
        tree("sizes")
        // Its label has an icon's space before it (" Add Widget")
        let confirm = springboard.buttons.matching(NSPredicate(format: "label ENDSWITH 'Add Widget'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        sleep(2)
        let done = springboard.buttons["Done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
    }

    func testWidgetOnTheHomeScreen() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Only on a simulator: on the iPhone it would change the home screen")
        #else
        // The app once, so the ghosts are installed and the widget has something to show
        let app = XCUIApplication()
        app.launchArguments = ["-skipTour", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 120))
        // To the home screen (a Home press can land in the app switcher)
        app.terminate()
        springboard.activate()
        sleep(2)
        if !findWidget() {
            addWidget()
            XCTAssertTrue(findWidget(), "the widget couldn't be put on the home screen")
        }
        // Wholly on screen (the home screen can scroll it partly out of view)
        let screen = springboard.frame
        for _ in 0..<3 where !screen.contains(widget.frame) {
            if widget.frame.maxY > screen.maxY { springboard.swipeUp() } else { springboard.swipeDown() }
            sleep(1)
        }
        sleep(3)
        shot("widget")
        // Its next messages (a round plays over a minute or so)
        sleep(20)
        shot("widget-later")
        #endif
    }
}
