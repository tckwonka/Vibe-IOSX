import XCTest
@testable import DeskCore

final class DeskCoreTests: XCTestCase {
    let area = CGRect(x: 0, y: 30, width: 1920, height: 1000)

    func testTilesCoverTheArea() {
        for odd in [CGRect(x: 0, y: 28, width: 1365, height: 701), area] {
            let sum = [Tile.topLeft, .topRight, .bottomLeft, .bottomRight].map { $0.frame(in: odd) }.reduce(0) { $0 + $1.width * $1.height }
            XCTAssertEqual(sum, odd.width * odd.height)
            XCTAssertEqual(Tile.left.frame(in: odd).maxX, Tile.right.frame(in: odd).minX)
        }
    }

    func testDropZones() {
        let s = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(Tile.target(at: CGPoint(x: 0, y: 400), in: s), .left)
        XCTAssertEqual(Tile.target(at: CGPoint(x: 999, y: 10), in: s), .topRight)
        XCTAssertEqual(Tile.target(at: CGPoint(x: 500, y: 0), in: s), .full)
        XCTAssertNil(Tile.target(at: CGPoint(x: 500, y: 799), in: s))
    }

    func testStackOrderAndMinimize() {
        var s = WindowStack()
        let a = s.open("a", size: CGSize(width: 800, height: 600), in: area), b = s.open("b", size: CGSize(width: 800, height: 600), in: area)
        XCTAssertNotEqual(a.frame.origin, b.frame.origin)
        XCTAssertEqual(s.front?.id, b.id)
        s.minimize(b.id); XCTAssertEqual(s.front?.id, a.id)
        s.raise(b.id); XCTAssertEqual(s.front?.id, b.id); XCTAssertFalse(s[b.id]!.minimized)
        for _ in 0..<60 { let w = s.open("c", size: CGSize(width: 900, height: 700), in: area); XCTAssertTrue(area.contains(w.frame.origin)) }
        s.setTile(a.id, .left); XCTAssertEqual(s.frame(of: a.id, in: area).width, 960)
        s.setTile(a.id, nil); XCTAssertEqual(s.frame(of: a.id, in: area), a.frame)
    }

    func testMoveAndResizeStayReachable() {
        let f = CGRect(x: 100, y: 100, width: 600, height: 400)
        let up = WindowStack.move(f, by: CGPoint(x: -5000, y: -5000), in: area)
        XCTAssertEqual(up.minY, 30); XCTAssertEqual(up.maxX, 80)
        XCTAssertEqual(WindowStack.move(f, by: CGPoint(x: 0, y: 5000), in: area).minY, area.maxY - WindowStack.titleBar)
        let small = WindowStack.resize(f, [.left, .top], by: CGPoint(x: 5000, y: 5000), in: area)
        XCTAssertEqual(small.size, WindowStack.minimum); XCTAssertEqual(small.maxX, f.maxX); XCTAssertEqual(small.maxY, f.maxY)
        XCTAssertEqual(WindowStack.fit(CGRect(x: 1500, y: 900, width: 1600, height: 900), in: CGRect(x: 0, y: 20, width: 800, height: 400)), CGRect(x: 0, y: 20, width: 800, height: 400))
        XCTAssertEqual(WindowStack.edges(at: CGPoint(x: 98, y: 98), of: f), [.left, .top])
        XCTAssertEqual(WindowStack.edges(at: CGPoint(x: 300, y: 300), of: f), [])
    }

    func testSessionRoundTrip() throws {
        var s = WindowStack()
        s.open("browser", size: CGSize(width: 800, height: 600), in: area, payload: ["url": "https://example.org"])
        XCTAssertEqual(try JSONDecoder().decode(WindowStack.self, from: JSONEncoder().encode(s)), s)
    }

    func testClicks() {
        var c = ClickCounter()
        let p = CGPoint(x: 5, y: 5)
        XCTAssertEqual([0, 0.2, 0.4, 0.6].map { c.press(.left, at: p, time: $0) }, [1, 2, 3, 1])
        XCTAssertEqual(c.press(.right, at: p, time: 0.7), 1)
        XCTAssertEqual(c.press(.right, at: CGPoint(x: 50, y: 5), time: 0.8), 1)
    }

    func testAddress() {
        func u(_ s: String) -> String { Address.url(from: s, engine: .duckduckgo)!.absoluteString }
        XCTAssertEqual(u("example.org"), "https://example.org")
        XCTAssertEqual(u(" https://a.de/x?y=1 "), "https://a.de/x?y=1")
        XCTAssertEqual(u("192.168.0.1:8080/x"), "http://192.168.0.1:8080/x")
        XCTAssertEqual(u("localhost:3000"), "http://localhost:3000")
        XCTAssertEqual(u("was ist 3.5"), "https://duckduckgo.com/?q=was%20ist%203.5")
        XCTAssertEqual(u("3.5"), "https://duckduckgo.com/?q=3.5")
        XCTAssertEqual(u("a+b&c"), "https://duckduckgo.com/?q=a%2Bb%26c")
        XCTAssertEqual(u("javascript:alert(1)").prefix(23), "https://duckduckgo.com/")
        XCTAssertEqual(Address.display(URL(string: "https://example.org/")), "example.org")
        XCTAssertEqual(Address.display(URL(string: "http://example.org/a")), "http://example.org/a")
    }

    func testFileNames() {
        let there: Set = ["Bild.png", "Bild 2.png", "Notiz"]
        XCTAssertEqual(FileNames.free("Bild.png", exists: there.contains), "Bild 3.png")
        XCTAssertEqual(FileNames.free("Notiz", exists: there.contains), "Notiz 2")
        XCTAssertEqual(FileNames.free("../../etc/x", exists: there.contains), "-..-etc-x")
        XCTAssertEqual(FileNames.sanitize("  "), "Ohne Titel")
    }

    func testTypingAndUndo() {
        var e = TextEngine()
        for c in "Grüße an" { e.insert(String(c), isTyping: true) }
        e.insert("\n", isTyping: true); e.insert("X", isTyping: true)
        XCTAssertEqual(e.string, "Grüße an\nX")
        _ = e.undo(); _ = e.undo(); XCTAssertEqual(e.string, "Grüße an")
        _ = e.undo(); XCTAssertEqual(e.string, "Grüße ")
        while e.canUndo { _ = e.undo() }
        XCTAssertEqual(e.string, "")
        while e.canRedo { _ = e.redo() }
        XCTAssertEqual(e.string, "Grüße an\nX")
    }

    func testMovementAndDeletion() {
        var e = TextEngine("Hallo schöne 👩‍👩‍👧 Welt\nzwei")
        e.move(.wordRight, extend: false); XCTAssertEqual(e.focus, 5)
        e.move(.lineEnd, extend: false); e.move(.wordLeft, extend: true); XCTAssertEqual(e.selected, "Welt")
        XCTAssertNotNil(e.delete(.left)); _ = e.delete(.left); _ = e.delete(.left)
        XCTAssertEqual(e.string, "Hallo schöne \nzwei")
        e.selectWord(at: 7); XCTAssertEqual(e.selected, "schöne")
        e.move(.left, extend: false); XCTAssertEqual(e.focus, 6)
        e.move(.end, extend: false); e.move(.lineStart, extend: true); XCTAssertEqual(e.selected, "zwei")
        e.select(0, 0); XCTAssertNil(e.delete(.left))
    }

    func testIndentIsOneStep() {
        var e = TextEngine("a\nb\nc")
        e.select(0, 3)
        XCTAssertEqual(e.indent(out: false).count, 2); XCTAssertEqual(e.string, "\ta\n\tb\nc"); XCTAssertEqual(e.selected, "a\n\tb")
        _ = e.indent(out: true); XCTAssertEqual(e.string, "a\nb\nc")
        _ = e.undo(); XCTAssertEqual(e.string, "\ta\n\tb\nc"); _ = e.undo(); XCTAssertEqual(e.string, "a\nb\nc")
    }

    /// Die Ansicht spielt nur die gemeldeten Aenderungen nach. Beide Texte muessen immer gleich bleiben.
    func testEditsReplayExactly() {
        var e = TextEngine("Start"), view = NSMutableString(string: "Start"), rng = SystemRandomNumberGenerator()
        func apply(_ edits: [TextEngine.Edit]) { for x in edits { view.replaceCharacters(in: x.range, with: x.text) } }
        for _ in 0..<4000 {
            switch Int.random(in: 0..<9, using: &rng) {
            case 0, 1, 2: apply([e.insert(["a", "ß ", "😀", "x\ny", " "].randomElement()!, isTyping: true)].compactMap { $0 })
            case 3: apply([e.delete([.left, .right, .wordLeft].randomElement()!)].compactMap { $0 })
            case 4: apply(e.undo())
            case 5: apply(e.redo())
            case 6: apply(e.indent(out: .random()))
            case 7: e.move([.left, .right, .lineStart, .lineEnd, .wordLeft, .wordRight].randomElement()!, extend: .random())
            default: let n = e.text.length; e.select(Int.random(in: 0...n), Int.random(in: 0...n))
            }
            XCTAssertEqual(e.string, view as String)
        }
        while e.canUndo { apply(e.undo()) }
        XCTAssertEqual(e.string, "Start"); XCTAssertEqual(view as String, "Start")
    }

    func testFind() {
        let e = TextEngine("eins Zwei eins")
        XCTAssertEqual(e.find("EINS", from: 1)?.location, 10)
        XCTAssertEqual(e.find("eins", from: 11)?.location, 0)
        XCTAssertEqual(e.find("eins", from: 10, backwards: true)?.location, 0)
        XCTAssertNil(e.find("drei", from: 0))
    }

    func testCalculator() {
        for (q, v) in [("3,5*(2+4)^2", 126), ("200 + 19%", 238), ("200-10%", 180), ("50% * 80", 40), ("-2^2", -4), ("2^-1", 0.5), ("1.000.000/4", 250_000), ("1.234,5+1", 1235.5), ("3.5*2", 7), ("√16+π-π", 4), ("8:2", 4)] {
            XCTAssertEqual(Calculator.evaluate(q) ?? .nan, v, accuracy: 1e-9, q)
        }
        for q in ["", "2+", "(3", "1/0", "a", "3)4"] { XCTAssertNil(Calculator.evaluate(q), q) }
        XCTAssertEqual(Calculator.format(0.1 + 0.2), "0,3"); XCTAssertEqual(Calculator.format(1_000_000), "1000000")
        XCTAssertTrue(Calculator.looksLikeMath("3*4")); XCTAssertFalse(Calculator.looksLikeMath("-3")); XCTAssertFalse(Calculator.looksLikeMath("https://a.de/1"))
    }

    func testMatch() {
        XCTAssertEqual(Match.score("ein", "Einstellungen"), 80); XCTAssertEqual(Match.score("ubung", "Meine Übung.txt"), 60)
        XCTAssertNil(Match.score("xyz", "Browser")); XCTAssertEqual(Match.score("goo doc", "Google Docs"), 50)
    }

    func testZip() throws {
        let z = try ZipArchive(Data(base64Encoded: "UEsDBBQAAAAIAIZNmF0AAAAAAgAAAAAAAAAHAAAAT3JkbmVyLwMAUEsDBBQAAAgIAIZNmF2ya4PWCwAAAHgAAAASAAAAT3JkbmVyL0dyw7zDn2UudHh0y0jMyclXyKA7CQBQSwMEFAAAAAAAAAAhAMJBJDUDAAAAAwAAAAcAAAByb2guYmluYWJjUEsDBBQAAAAIAIZNmF2379yDAwAAAAEAAAAKAAAAX19NQUNPU1gveDMEAFBLAQIUAxQAAAAIAIZNmF0AAAAAAgAAAAAAAAAHAAAAAAAAAAAAEAD9QQAAAABPcmRuZXIvUEsBAhQDFAAACAgAhk2YXbJrg9YLAAAAeAAAABIAAAAAAAAAAAAAAIABJwAAAE9yZG5lci9HcsO8w59lLnR4dFBLAQIUAxQAAAAAAAAAIQDCQSQ1AwAAAAMAAAAHAAAAAAAAAAAAAACAAWIAAAByb2guYmluUEsBAhQDFAAAAAgAhk2YXbfv3IMDAAAAAQAAAAoAAAAAAAAAAAAAAIABigAAAF9fTUFDT1NYL3hQSwUGAAAAAAQABADiAAAAtQAAAAkAS29tbWVudGFy")!)
        XCTAssertEqual(z.entries.map { $0.path.joined(separator: "/") }, ["Ordner", "Ordner/Grüße.txt", "roh.bin"])
        XCTAssertTrue(z.entries[0].isFolder); XCTAssertEqual(z.entries[1].size, 120); XCTAssertEqual(z.entries[1].method, 8)
        let raw = try z.packed(z.entries[2]); XCTAssertEqual(raw, Data("abc".utf8)); XCTAssertEqual(ZipArchive.crc(raw), z.entries[2].crc)
        XCTAssertThrowsError(try ZipArchive(Data(base64Encoded: "UEsDBBQAAAAAAIZNmF2DFtyMAQAAAAEAAAAJAAAAYS8uLi8uLi9ieFBLAQIUAxQAAAAAAIZNmF2DFtyMAQAAAAEAAAAJAAAAAAAAAAAAAACAAQAAAABhLy4uLy4uL2JQSwUGAAAAAAEAAQA3AAAAKAAAAAAA")!)); XCTAssertThrowsError(try ZipArchive(Data("kein zip, aber lang genug fuer das Ende".utf8)))
        for n in stride(from: 0, to: z.data.count, by: 7) { if let half = try? ZipArchive(z.data.prefix(n)) { for e in half.entries { _ = try? half.packed(e) } } }
    }

    func testSpaces() throws {
        let area = CGRect(x: 0, y: 28, width: 1920, height: 980)
        var s = WindowStack()
        let a = s.open("a", size: CGSize(width: 500, height: 400), in: area).id
        s.space = 1; XCTAssertNil(s.front)
        let b = s.open("b", size: CGSize(width: 500, height: 400), in: area).id
        XCTAssertEqual(s.front?.id, b)
        s.raise(a); XCTAssertEqual(s.space, 0); XCTAssertEqual(s.front?.id, a)
        s.move(a, to: 1); XCTAssertEqual(s.front?.id, a); s.space = 9; XCTAssertEqual(s.space, WindowStack.spaces - 1)
        XCTAssertEqual(try JSONDecoder().decode(WindowStack.self, from: JSONEncoder().encode(s)), s)
        // Sitzung aus einer Fassung ohne Schreibtische
        let old = #"{"windows":[{"id":"\#(UUID().uuidString)","app":"x","frame":[[0,0],[400,300]],"minimized":false,"payload":{}}]}"#
        XCTAssertEqual(try JSONDecoder().decode(WindowStack.self, from: Data(old.utf8)).front?.app, "x")
    }
}
