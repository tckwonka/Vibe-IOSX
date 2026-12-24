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
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-UTMTestMode", "YES", "-PDKeyboard", "us"] + (reset ? ["-UTMTestReset", "YES"] : [])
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
        // Kopplungsbefehl in die Zwischenablage, er wird unten im Gast eingefuegt
        let pair = app.buttons.matching(identifier: "pd.pair").firstMatch
        for _ in 1...4 where !(pair.exists && pair.isHittable) { app.swipeUp() }
        pair.tap()
        for _ in 1...4 where !start.isHittable { app.swipeDown() }
        start.tap()
        var shown = 0, last = 0, same = 0
        for i in 1...90 {
            sleep(10)
            snapshot(String(format: "boot-%03d", i * 10))
            XCTAssertEqual(app.state, .runningForeground)
            shown = guestPixels()
            // scripts/test-ios.sh liest das Bild mit und meldet die Eingabezeile; ohne das Skript zaehlt ein ruhiges Bild
            if FileManager.default.fileExists(atPath: "/tmp/pd-boot") {
                if FileManager.default.fileExists(atPath: "/tmp/pd-boot/bereit") { break }
                continue
            }
            same = shown == last ? same + 1 : 0
            last = shown
            if shown > 20_000 && i >= 12 && same >= 8 { break }
        }
        XCTAssertGreaterThan(shown, 20_000, "Der Gast zeigt kein Bild")
        // Bildschirmtastatur der App: der Befehl und seine Ausgabe muessen auf dem Bild des Gasts erscheinen
        let keyboard = app.buttons.matching(NSPredicate(format: "label IN %@", ["Keyboard", "Tastatur"])).firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "Tastaturknopf fehlt")
        // Auf einem ausgelasteten Rechner wird aus dem Tippen ein langes Druecken, das oeffnet das Menue der Tastenkuerzel
        for _ in 1...3 {
            keyboard.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 10) { break }
            let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Schließen"])).firstMatch
            if close.exists { close.tap(); sleep(2) }
        }
        // Einfuehrung der iOS-Tastatur auf frischen Simulatoren
        let intro = app.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "Fortfahren", "Weiter"])).firstMatch
        if intro.waitForExistence(timeout: 5) { intro.tap() }
        sleep(2)
        snapshot("tastatur")
        let before = guestPixels()
        for key in ["i", "d"] {
            let cap = app.keyboards.keys.matching(NSPredicate(format: "label ==[c] %@", key)).firstMatch
            XCTAssertTrue(cap.waitForExistence(timeout: 5), "Taste \(key) fehlt")
            cap.tap()
        }
        app.keyboards.buttons["Return"].firstMatch.tap()
        sleep(40)  // ohne JIT dauert schon ein Programmstart mehrere Sekunden
        XCTAssertNotEqual(guestPixels(), before, "Eingabe veraendert das Bild nicht")
        let paste = app.buttons.matching(NSPredicate(format: "label IN %@", ["Paste", "Einfügen", "Einsetzen"])).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "Knopf zum Einfuegen fehlt")
        paste.tap()
        sleep(30)
        app.keyboards.buttons["Return"].firstMatch.tap()
        sleep(15)
        // Ohne Tastatur ist die ganze Konsole zu sehen. Den Text darauf prueft scripts/test-ios.sh,
        // denn ein geaendertes Bild allein koennte auch ein Neustart des Gasts sein.
        keyboard.tap()
        sleep(3)
        snapshot("getippt")

        // In den Hintergrund: die App speichert die Sitzung. scripts/test-ios.sh beendet sie danach.
        XCUIDevice.shared.press(.home)
        sleep(45)
    }

    /// Laeuft nach testGuestBoots mit einer frisch gestarteten App.
    func testGuestResumes() throws {
        launch(reset: false)
        let resume = element("pd.start")
        snapshot("gespeichert")
        XCTAssertEqual(resume.label, "Fortsetzen")
        XCTAssertEqual(element("pd.status").label, "Sitzung ist gespeichert")
        resume.tap()
        sleep(30)
        snapshot("fortgesetzt")
        XCTAssertGreaterThan(guestPixels(), 20_000, "Nach dem Fortsetzen fehlt das Bild")

        // scripts/test-ios.sh steckt jetzt fuenfmal einen Monitor an und ab; die App muss dabei weiterlaufen
        let sync = URL(fileURLWithPath: "/tmp/pd-monitor")
        guard FileManager.default.fileExists(atPath: sync.path) else { return }
        try Data().write(to: sync.appendingPathComponent("bereit"))
        for _ in 1...100 where !FileManager.default.fileExists(atPath: sync.appendingPathComponent("fertig").path) {
            sleep(5)
            XCTAssertEqual(app.state, .runningForeground)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: sync.appendingPathComponent("fertig").path), "Monitorwechsel nicht beendet")
        snapshot("nach-monitor")
    }

    /// Helle Bildpunkte im mittleren Teil des Bildschirms (ohne Werkzeugleiste und Tastatur).
    private func guestPixels() -> Int {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let area = CGRect(x: 0, y: image.height / 8, width: image.width, height: image.height / 2)
        guard let part = image.cropping(to: area) else { return 0 }
        var bytes = [UInt8](repeating: 0, count: part.width * part.height)
        let context = CGContext(data: &bytes, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        return bytes.reduce(0) { $0 + ($1 > 128 ? 1 : 0) }
    }
}
