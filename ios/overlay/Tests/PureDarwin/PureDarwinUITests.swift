// PureDarwin Phone, Apache-2.0.
import XCTest

/// Bedient die eigene Startansicht im Simulator.
final class PureDarwinUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(reset: Bool) {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-UTMTestMode", "YES"] + (reset ? ["-UTMTestReset", "YES"] : [])
        app.launch()
    }

    private func element(_ id: String, timeout: TimeInterval = 20, line: UInt = #line) -> XCUIElement {
        let found = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: timeout), "\(id) fehlt", line: line)
        return found
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHomeScreenAndAdvancedSettings() {
        launch(reset: true)
        XCTAssertEqual(element("pd.title").label, "PureDarwin")
        XCTAssertEqual(element("pd.status").label, "Noch nicht eingerichtet")
        XCTAssertTrue(element("pd.import").isEnabled)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "pd.start").firstMatch.exists)
        snapshot("home")
        element("pd.advanced").tap()
        element("pd.back").tap()
        _ = element("pd.import")
        sleep(30)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(element("pd.title").isHittable)
    }

    /// Braucht ein echtes Image im Dokumentenordner; scripts/test-ios.sh legt es dorthin.
    func testGuestBoots() throws {
        launch(reset: false)
        let setup = app.descendants(matching: .any).matching(identifier: "pd.setup").firstMatch
        if setup.waitForExistence(timeout: 10) {
            setup.tap()
        } else if !app.descendants(matching: .any).matching(identifier: "pd.start").firstMatch.exists {
            throw XCTSkip("kein Image im Dokumentenordner")
        }
        let start = element("pd.start", timeout: 180)
        snapshot("installed")
        start.tap()
        for i in 1...12 {
            sleep(10)
            snapshot(String(format: "boot-%03d", i * 10))
            XCTAssertEqual(app.state, .runningForeground)
        }
    }
}
