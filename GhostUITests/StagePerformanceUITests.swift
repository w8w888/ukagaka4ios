import XCTest

/// Debug builds only: how much the app works while ghosts stand on the stage, with one ghost and with several (the
/// stage lagged with several). Not run by default: set TEST_RUNNER_UKAGAKA_PERF=1 in xcodebuild's environment.
/// It changes which ghosts are on the stage, as GhostGalleryUITests does.
final class StagePerformanceUITests: XCTestCase {
    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["UKAGAKA_PERF"] == "1" else { throw XCTSkip("measured only when asked") }
    }

    func measureStage(_ ghosts: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-skipTour", "YES", "-openStage", ghosts]
        app.launch()
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout: 180), "the stage didn't open")
        sleep(25)  // greetings and first animations
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            sleep(10)
        }
        app.terminate()
    }

    /// Debug builds reinstall the test ghosts at launch after an importer change (BundledGhosts.testGhostsVersion), for a
    /// few minutes, using the CPU: let that finish before anything is measured
    func test0Settle() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipTour", "YES"]
        app.launch()
        sleep(300)
        app.terminate()
    }

    func testEmptyStage() { measureStage(" ") }

    func testOneGhost() { measureStage("Emily") }

    func testFiveGhosts() { measureStage("Emily,Taromati2,翔子,SSP Angel,Needle") }
}
