import XCTest

/// Echte Beruehrungen und die echte Bildschirmtastatur, ohne Monitor. Alles andere prueft der Selbsttest in der App.
final class DeskUITests: XCTestCase {
    func testTouchAndKeyboard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        let editor = app.descendants(matching: .any)["Texte"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let text = app.textViews["Text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        app.buttons["Tastatur"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.textViews["Tasten"].typeText("Hallo Welt")
        shot("getippt")
        XCTAssertEqual(text.value as? String, "Hallo Welt")
        app.keyboards.keys.element(boundBy: 0).tap()
        app.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual((text.value as? String)?.hasPrefix("Hallo Wel"), true)
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2)
        XCTAssertEqual((text.value as? String)?.hasPrefix("Hallo Wel"), true, "Text nach App-Wechsel weg")
        shot("zurueck")
    }
    private func shot(_ n: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a)
    }
}
