import XCTest

/// The app driven as a person would, on a simulator or the iPhone (scripts/check/check.sh ui | device): the stage, each
/// screen its menus lead to, a ghost's menu and the welcome tour. Every test keeps screenshots in the result bundle,
/// which check.sh saves as PNGs to look over.
///
/// They run against the app's real data (on the iPhone, the user's own), so they look and open things but don't change
/// settings or which ghosts are out: the stage opens as it was left, and the tests use the first ghost on it.
final class StageUITests: XCTestCase {
    var app: XCUIApplication!

    /// A ghost every install has (bundled), for the Ghost Library's page
    static let ghost = "Nini-tan"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Straight to the stage as it was left (no tour)
        app.launchArguments = ["-skipTour", "YES"]
        app.launch()
        // A fresh install puts the bundled ghosts in place and the engines load first
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 120), "the stage didn't open")
        // And its first ghost is on it (a launch that reinstalls the bundled ghosts redraws the stage when they're in,
        // which would close a menu opened before)
        XCTAssertTrue(character.waitForExistence(timeout: 120), "no ghost came on the stage")
    }

    override func tearDown() {
        app.terminate()
    }

    // MARK: Helpers

    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Opens the ☰ menu and picks `item` (its identifier, `menu.…`)
    func menu(_ item: String) {
        app.buttons["menu"].tap()
        let button = app.buttons[item]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "\(item) isn't in the menu")
        button.tap()
    }

    /// The first ghost's main character
    var character: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'character.' AND identifier ENDSWITH '.0'")).firstMatch
    }

    /// Closes the sheet on screen with its Done button
    func done() {
        let button = app.buttons["Done"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    // MARK: Tests

    func testStageShowsTheGhost() {
        XCTAssertTrue(character.waitForExistence(timeout: 30), "no ghost on the stage")
        // Its greeting
        sleep(4)
        shot("stage")
    }

    func testTappingAGhostAnswers() {
        XCTAssertTrue(character.waitForExistence(timeout: 30))
        sleep(6)  // past the greeting
        character.tap()
        sleep(3)
        shot("stage-tapped")
    }

    func testGhostMenu() {
        XCTAssertTrue(character.waitForExistence(timeout: 30))
        character.twoFingerTap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), "the ghost's menu didn't open")
        shot("ghost-menu")
        done()
    }

    func testGhostLibrary() {
        menu("menu.ghosts")
        XCTAssertTrue(app.navigationBars["Ghosts"].waitForExistence(timeout: 10))
        shot("ghosts")
        let row = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", Self.ghost)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        sleep(1)
        shot("ghost-page")
        app.swipeUp()
        shot("ghost-page-2")
    }

    func testSettings() {
        menu("menu.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        shot("settings")
        app.swipeUp()
        shot("settings-2")
        app.swipeUp()
        shot("settings-3")
        done()
    }

    func testWidgetEditor() {
        menu("menu.widget")
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        shot("widget-editor")
        app.swipeUp()
        shot("widget-editor-2")
        done()
    }

    func testBackgroundFromTheStage() {
        menu("menu.background")
        XCTAssertTrue(app.navigationBars["Background"].waitForExistence(timeout: 10))
        sleep(1)
        shot("background")
        done()
    }

    func testConversationLog() {
        menu("menu.log")
        sleep(1)
        shot("log")
        done()
    }

    func testWelcomeTour() {
        app.buttons["menu"].tap()
        app.buttons["menu.help"].tap()
        app.buttons["Welcome Tour"].tap()
        sleep(3)
        shot("tour")
    }
}
