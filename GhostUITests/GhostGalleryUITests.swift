import XCTest

/// Debug builds only: each test ghost (Ghost_Widget_Project/TestGhosts) opened on the stage and in the Widget Editor's
/// preview, with screenshots to look over (scripts/check/check.sh ui | device, then GhostGalleryUITests). Not run by
/// default: set TEST_RUNNER_UKAGAKA_GALLERY=1 in xcodebuild's environment, before the command (it reaches the tests as
/// UKAGAKA_GALLERY; as a build setting after the command it doesn't).
///
/// TEST_RUNNER_UKAGAKA_GALLERY_ONLY=Elsen,Emily opens only those ghosts.
///
/// It changes which ghosts are on the stage (`-openStage`), so on the iPhone the stage is left showing the last ghost.
final class GhostGalleryUITests: XCTestCase {
    /// Part of each ghost's installed name (its install.txt name made safe as a folder name)
    static let ghosts = [
        "Emily", "翔子", "MobileMaster", "このみ", "ぽにゃづま", "Taromati2", "Elsen",
        "SSP Angel", "Needle", "Garden of Lost Souls", "YAYA"
    ]

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["UKAGAKA_GALLERY"] == "1" else { throw XCTSkip("the gallery runs only when asked") }
    }

    func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipTour", "YES"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 180), "the stage didn't open")
        return app
    }

    func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The first launch installs the test ghosts not yet in (each once); wait for them all
    func test0Install() {
        let app = launch([])
        sleep(150)
        shot(app, "00-installed")
        app.terminate()
    }

    func test1Each() {
        let only = ProcessInfo.processInfo.environment["UKAGAKA_GALLERY_ONLY"].map { $0.split(separator: ",").map(String.init) }
        for (index, ghost) in Self.ghosts.enumerated() where only.map({ $0.contains(ghost) }) ?? true {
            let n = String(format: "%02d", index + 1)
            let app = launch(["-openStage", ghost, "-previewGhost", ghost])
            let character = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'character.'")).firstMatch
            if !character.waitForExistence(timeout: 60) { shot(app, "\(n)-\(ghost)-no-character") }
            sleep(7)  // its greeting
            shot(app, "\(n)-\(ghost)-stage")
            if character.exists {
                character.tap()
                sleep(4)
                shot(app, "\(n)-\(ghost)-tapped")
            }
            app.buttons["menu"].tap()
            let widget = app.buttons["menu.widget"]
            if widget.waitForExistence(timeout: 5) {
                widget.tap()
                sleep(3)
                shot(app, "\(n)-\(ghost)-widget")
            }
            app.terminate()
        }
    }
}
