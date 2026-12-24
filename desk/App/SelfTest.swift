// VibeDesk, Apache-2.0. Nur in Debug-Builds: bedient den echten Desktop ueber dieselben Wege wie Maus und Tastatur.
#if DEBUG
import UIKit
import WebKit

/// Start mit `-selftest http://localhost:8791/`. Jede Pruefung schreibt eine Zeile "DESKTEST PASS|FAIL Name".
@MainActor enum SelfTest {
    nonisolated static var isRequested: Bool { UserDefaults.standard.string(forKey: "selftest") != nil || visits != nil }
    /// `-besuch "https://… https://…"` laedt echte Seiten nacheinander, damit ein Bild davon entstehen kann.
    nonisolated private static var visits: String? { UserDefaults.standard.string(forKey: "besuch") }
    private static var base: String { UserDefaults.standard.string(forKey: "selftest")! }
    private static var d: DesktopView { Desk.shared.desktop }
    private struct Miss: Error { let s: String }

    /// Meldet, wenn die Oberflaeche laenger als 2 s steht. test.sh haelt dann fest, wo.
    nonisolated private static func watchForHangs() {
        Thread.detachNewThread {
            while true {
                let answered = DispatchSemaphore(value: 0), t = CACurrentMediaTime()
                DispatchQueue.main.async { answered.signal() }
                if answered.wait(timeout: .now() + 2) == .timedOut {
                    print("DESKTEST STEHT"); fflush(stdout)
                    answered.wait()
                    print(String(format: "DESKTEST STAND %.1f s", CACurrentMediaTime() - t)); fflush(stdout)
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
    }
    nonisolated static func run() { watchForHangs(); Task { @MainActor in if let visits { await visit(visits) } else { await all() } } }
    private static func log(_ s: String) { print("DESKTEST " + s); fflush(stdout) }
    private static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    private static func until(_ what: String, _ limit: Double = 8, _ info: () -> String = { "" }, _ f: () async -> Bool) async throws {
        let end = CACurrentMediaTime() + limit
        var last = CACurrentMediaTime()
        while last < end {
            if await f() { return }
            await wait(0.05)
            let now = CACurrentMediaTime(), gap = now - last
            last = now
            if gap > 5 { log(String(format: "INFO Pause von %.0f s beim Warten auf: %@", gap, what)) }
        }
        // Haelt der Rechner den Simulator an, ist die Zeit um, ohne dass die App rechnen durfte. Einmal zaehlt es noch.
        if await f() { return }
        throw Miss(s: "Zeit abgelaufen: " + what + " " + info())
    }
    private static func same<T: Equatable>(_ a: T, _ b: T, _ what: String = "") throws { if a != b { throw Miss(s: "\(what) erwartet \(b), bekommen \(a)") } }
    private static func check(_ name: String, _ f: () async throws -> Void) async {
        let t = CACurrentMediaTime()
        do { try await f(); log(String(format: "PASS %@ (%.1f s)", name, CACurrentMediaTime() - t)) } catch { log("FAIL \(name): " + ((error as? Miss)?.s ?? error.localizedDescription).replacingOccurrences(of: "\n", with: "⏎")) }
    }

    // MARK: Bedienen

    private static func click(_ p: CGPoint, _ b: PointerButton = .left, times: Int = 1) async {
        Desk.shared.movePointer(to: p); await wait(0.5) // Abstand, damit zwei Pruefungen keinen Doppelklick ergeben
        for _ in 0..<times { Desk.shared.click(b) }
        await wait(0.05)
    }
    private static func drag(_ a: CGPoint, _ b: CGPoint) async {
        Desk.shared.movePointer(to: a); await wait(0.5); Desk.shared.press(.left)
        for i in 1...8 { let f = CGFloat(i) / 8; Desk.shared.movePointer(to: CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)); await wait(0.02) }
        Desk.shared.release(.left); await wait(0.05)
    }
    private static func type(_ s: String) { for c in s { d.text(String(c)) } }
    private static func key(_ k: String, _ m: Modifiers = []) { d.key(KeyStroke(key: k, code: k, modifiers: m)) }
    private static func find(_ name: String, in v: UIView? = nil) -> UIView? {
        for s in (v ?? d).subviews.reversed() where !s.isHidden {
            if s.accessibilityIdentifier == name { return s }
            if let f = find(name, in: s) { return f }
        }
        return nil
    }
    private static func clickNamed(_ n: String) async throws {
        guard let v = find(n) else { throw Miss(s: "„\(n)“ nicht gefunden") }
        await click(v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: d))
    }

    // MARK: Webseite

    private static var browser: BrowserContent { d.contents(BrowserContent.self).last! }
    private static var web: WKWebView { browser.surface!.webView }
    private static func js(_ s: String) async -> Any? { try? await web.callAsyncJavaScript("return (\(s))", arguments: [:], in: nil, contentWorld: .page) }
    private static func text(_ s: String) async -> String { (await js("String(\(s))") as? String) ?? "nichts" }
    private static func settle() async throws { try await until("Seite antwortet") { browser.surface!.isIdle }; await wait(0.05) }
    private static func point(_ id: String, dx: CGFloat = 0.5) async throws -> CGPoint {
        guard let r = await js("(()=>{const r=document.getElementById('\(id)').getBoundingClientRect();return [r.left,r.top,r.width,r.height]})()") as? [NSNumber] else { throw Miss(s: "Element \(id) fehlt") }
        let n = r.map { CGFloat(truncating: $0) }, k = web.scrollView.zoomScale * web.pageZoom, s = browser.surface!
        return s.convert(CGPoint(x: (n[0] + n[2] * dx) * k, y: (n[1] + n[3] / 2) * k), to: d)
    }
    private static func clickElement(_ id: String, dx: CGFloat = 0.5, times: Int = 1) async throws { await click(try await point(id, dx: dx), times: times); try await settle() }
    private static func load(_ path: String = "") async throws {
        key("l", .command); type(base + path); key("Enter")
        try await until("Seite lädt", 40) { !web.isLoading && web.url?.absoluteString.hasPrefix(base) == true }
        // Die Seite ist erst bedienbar, wenn iOS die neue Breite uebernommen hat
        try await until("Testseite", 10) { await text("typeof log") == "object" && abs(web.scrollView.zoomScale - 1) < 0.01 }
        await wait(0.5)
    }

    private static func visit(_ list: String) async {
        await wait(2); d.closeAll(); d.open(.browser); d.toggleZoom(d.stack.front!.id)
        for (i, s) in list.split(separator: " ").enumerated() {
            guard let u = URL(string: String(s)) else { continue }
            let t = CACurrentMediaTime()
            browser.load(u)
            let done = (try? await until("Seite", 25) { !web.isLoading && web.url?.host != nil }) != nil
            let time = CACurrentMediaTime() - t
            await wait(3)
            log(String(format: "SEITE %d %@ %@ %.1f s, %@ breit", i + 1, u.host ?? "", done ? "geladen" : "laedt noch nach", time, await text("innerWidth")))
            await wait(12)
        }
        log("FERTIG")
    }
    private static func all() async {
        await wait(2)
        log("INFO Bildschirm \(Desk.shared.hasMonitor ? "Monitor" : "iPhone"), Desktop \(Int(d.bounds.width))x\(Int(d.bounds.height)), iOS \(UIDevice.current.systemVersion), Szenen \(UIApplication.shared.connectedScenes.count)")
        for u in (try? FileManager.default.contentsOfDirectory(at: FileStore.documents, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent != "Downloads" { try? FileManager.default.removeItem(at: u) }

        await check("Editor: tippen, Umlaute, rückgängig") {
            try await clickNamed("Texte")
            guard let e = d.front as? EditorContent else { throw Miss(s: "Editor nicht vorn") }
            type("Grüße @€ äöüß"); key("Enter"); type("zwei"); key("z", .command)
            guard let t = find("Text", in: e) as? UITextView else { throw Miss(s: "Textfeld fehlt") }
            try same(t.text, "Grüße @€ äöüß\n", "Text"); type("zwei")
            key("a", .command); key("c", .command); key("ArrowRight"); key("v", .command)
            try same(t.text, "Grüße @€ äöüß\nzweiGrüße @€ äöüß\nzwei", "Kopie")
        }
        await check("Editor: sichern, Inhalt byteweise gleich") {
            key("s", .command); type("Test ä"); key("Enter")
            let u = FileStore.documents.appendingPathComponent("Test ä.txt")
            try await until("Datei da") { FileManager.default.fileExists(atPath: u.path) }
            try same(try String(contentsOf: u, encoding: .utf8), "Grüße @€ äöüß\nzweiGrüße @€ äöüß\nzwei")
        }
        await check("Fenster: ziehen, andocken, Größe ändern") {
            guard let w = d.stack.front else { throw Miss(s: "kein Fenster") }
            let f = d.stack.frame(of: w.id, in: d.area), grip = CGPoint(x: f.midX, y: f.minY + 14)
            await drag(grip, CGPoint(x: grip.x + 30, y: grip.y + 20))
            let g = d.stack.frame(of: w.id, in: d.area); try same(g.minX - f.minX, 30, "x"); try same(g.minY - f.minY, 20, "y")
            await drag(CGPoint(x: g.minX, y: g.midY), CGPoint(x: g.minX + 40, y: g.midY)); try same(d.stack.frame(of: w.id, in: d.area).width, g.width - 40, "Breite")
            await drag(CGPoint(x: g.midX - 20, y: g.minY + 14), CGPoint(x: 0, y: d.bounds.midY)); try same(d.stack[w.id]?.tile, .left, "Kachel")
            key("ArrowDown", [.control, .option]); try same(d.stack[w.id]?.tile, nil)
        }
        await check("Browser: Seite laden über die Adresszeile") {
            d.open(.browser); d.toggleZoom(d.stack.front!.id); try await load()
        }
        await check("Web: Link und Ereignisfolge") {
            try await clickElement("link"); try same(await text("location.hash"), "#ziel")
            try same(await text("log.filter(x=>!x.startsWith('focus')).join()"), "pointerdown:link,mousedown:link,pointerup:link,mouseup:link,click:link")
        }
        await check("Web: Feld tippen, Fokus gemeldet, absenden") {
            try await clickElement("name"); type("Grüße @"); try await settle()
            try same(await text("name_.value"), "Grüße @")
            try same(await text("log.includes('focusin:name')"), "true", "Fokusereignis")
            key("ArrowLeft"); key("Backspace"); type("_"); key("Enter"); try await settle()
            try same(await text("log.includes('submit:Grüße_@')"), "true", "Absenden")
        }
        await check("Web: Schreibmarke liegt im Feld") {
            guard let s = browser.surface, let c = s.subviews.last, !c.isHidden else { throw Miss(s: "keine Schreibmarke") }
            let p = try await point("name", dx: 0), q = s.convert(c.center, to: d); if abs(q.y - p.y) > 14 || q.x < p.x || q.x > p.x + 200 { throw Miss(s: "Marke bei \(q), Feld bei \(p)") }
        }
        await check("Web: mehrzeilig, Pfeile, markieren, ausschneiden, einfügen") {
            try await clickElement("ta"); type("abc"); key("Enter"); type("defgh"); key("ArrowUp"); type("1"); try await settle()
            try same(await text("ta.value"), "abc1\ndefgh")
            key("a", .command); key("x", .command); try await settle(); try same(await text("ta.value"), ""); key("v", .command); try await settle()
            try same(await text("ta.value"), "abc1\ndefgh", "nach Einfügen")
        }
        await check("Web: contenteditable") {
            try await clickElement("ce", dx: 0.9); key("End"); type(" mehr"); key("Enter"); type("Z2"); try await settle()
            try same(await text("ce.innerText.trimEnd().replace(/\\u00a0/g,' ')"), "Text mehr\nZ2")
        }
        await check("Web: Auswahlliste") {
            try await clickElement("se"); try await until("Menü") { d.hasMenu }; type("Zw"); key("Enter"); try await settle(); try same(await text("se.value"), "Zwei")
        }
        await check("Web: Haken und Schieberegler") {
            try await clickElement("cb"); try same(await text("cb.checked"), "true"); try await clickElement("lb"); try same(await text("cb.checked"), "false")
            await drag(try await point("rg", dx: 0.05), try await point("rg", dx: 0.5)); try await settle(); try same(await text("rg.value"), "50")
        }
        await check("Web: Text markieren und kopieren") {
            await drag(try await point("para", dx: 0.002), try await point("para", dx: 0.2)); try await settle(); UIPasteboard.general.string = "leer"; key("c", .command); try await settle(); await wait(0.2)
            let s = UIPasteboard.general.string ?? ""; if !s.hasPrefix("Alpha") { throw Miss(s: "kopiert: \(s)") }
        }
        await check("Web: Ziehen und Ablegen") {
            await drag(try await point("dq"), try await point("dz")); try await settle(); try same(await text("dz.textContent"), "Fracht")
        }
        await check("Web: Hover-Menü") {
            Desk.shared.movePointer(to: try await point("menu")); await wait(0.4); try same(await text("getComputedStyle(sub).display"), "block")
        }
        await check("Web: Scrollen innen und Seite") {
            Desk.shared.movePointer(to: try await point("sc")); Desk.shared.scroll(CGPoint(x: 0, y: 100)); try await settle(); await wait(0.1)
            let k = web.scrollView.zoomScale * web.pageZoom, inner = Double(await text("sc.scrollTop")) ?? 0
            if abs(inner - 100 / Double(k)) > 2 { throw Miss(s: "innen \(inner), Maßstab \(k)") }
            Desk.shared.movePointer(to: try await point("para", dx: 0.9)); Desk.shared.scroll(CGPoint(x: 0, y: 60)); try await settle(); await wait(0.2)
            if (Double(await text("scrollY")) ?? 0) < 30 { throw Miss(s: "Seite bei \(await text("scrollY"))") }
            _ = await js("scrollTo(0,0)"); await wait(0.2)
        }
        await check("Web: fremder Rahmen, Klick und Text") {
            let p = try await point("fr", dx: 0), k = web.scrollView.zoomScale * web.pageZoom, top = (await js("fr.getBoundingClientRect().top - (fr.getBoundingClientRect().top+fr.getBoundingClientRect().height/2)") as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
            let o = CGPoint(x: p.x + 5 * k, y: p.y + (top + 5) * k)
            Desk.shared.movePointer(to: CGPoint(x: o.x + 60 * k, y: o.y + 35 * k)); await wait(0.5)
            await click(CGPoint(x: o.x + 60 * k, y: o.y + 35 * k)); try await settle()
            await click(CGPoint(x: o.x + 60 * k, y: o.y + 80 * k)); type("innen"); try await settle(); await wait(0.2)
            guard let f = browser.surface!.frames.values.first else { throw Miss(s: "Rahmen nicht gemeldet") }
            let r = try? await web.callAsyncJavaScript("return b.textContent+' '+i.value", arguments: [:], in: f, contentWorld: .page) as? String
            try same(r ?? "", "geklickt innen")
        }
        await check("Web: Vollbild füllt den Desktop") {
            _ = await js("host.addEventListener('click',()=>fr.requestFullscreen(),{once:true})")
            try await clickElement("host"); await wait(0.4)
            try same(browser.superview?.superview?.frame.size, d.bounds.size); key("Escape"); await wait(0.3)
            if browser.superview?.superview?.frame.size == d.bounds.size { throw Miss(s: "Vollbild bleibt an") }
        }
        await check("Web: neuer Tab durch die Seite") {
            let n = browser.tabs.count
            _ = await js("host.addEventListener('click',()=>window.open('\(base)','_blank'),{once:true})"); try await clickElement("host"); await wait(0.8)
            try same(browser.tabs.count, n + 1); key("w", .command); await wait(0.2); try same(browser.tabs.count, n)
        }
        await check("Web: Download landet in Downloads") {
            let u = FileStore.downloads.appendingPathComponent("probe.txt"); try? FileManager.default.removeItem(at: u)
            _ = await js("location.assign('\(base)download')"); try await until("Datei", 10, { Downloads.shared.state + ", Seite " + (web.url?.path ?? "-") }) { (try? String(contentsOf: u, encoding: .utf8)) == "Probe\n" }
        }
        await check("Dateien: Ordner, umbenennen, kopieren, Papierkorb, zurücklegen") {
            let doc = FileStore.documents, fm = FileManager.default
            d.open(.files, payload: ["path": "dok:"]); key("n", [.command, .shift]); type("Ordner A"); key("Enter"); await wait(0.1)
            try same(fm.fileExists(atPath: doc.appendingPathComponent("Ordner A").path), true, "Ordner")
            type("test"); key("c", .command); key("v", .command); await wait(0.1); try same(fm.fileExists(atPath: doc.appendingPathComponent("Test ä 2.txt").path), true, "Kopie")
            await wait(0.9); type("test ä 2"); key("Delete"); await wait(0.1)
            try same(fm.fileExists(atPath: doc.appendingPathComponent("Test ä 2.txt").path), false, "Papierkorb")
            guard let t = try fm.contentsOfDirectory(at: FileStore.trash, includingPropertiesForKeys: nil).first(where: { $0.lastPathComponent.hasPrefix("Test ä 2") }) else { throw Miss(s: "nicht im Papierkorb") }
            try FileStore.restore(t); try same(fm.fileExists(atPath: doc.appendingPathComponent("Test ä 2.txt").path), true, "zurückgelegt")
        }
        await check("Dateien: auf Ordner ziehen, ZIP packen und entpacken") {
            let doc = FileStore.documents, fm = FileManager.default
            d.open(.files, payload: ["path": "dok:"]); await wait(0.3)
            @MainActor func row(_ n: String) throws -> CGPoint { guard let v = find(n, in: d.front) else { throw Miss(s: "Zeile \(n) fehlt") }; return v.convert(CGPoint(x: 20, y: v.bounds.midY), to: d) }
            await drag(try row("Test ä 2.txt"), try row("Ordner A")); await wait(0.2)
            let moved = doc.appendingPathComponent("Ordner A/Test ä 2.txt"); try same(fm.fileExists(atPath: moved.path), true, "verschoben")
            let z: URL = try await withCheckedThrowingContinuation { c in Zip.pack([doc.appendingPathComponent("Ordner A")], in: doc) { c.resume(with: $0) } }
            let o: URL = try await withCheckedThrowingContinuation { c in Zip.unpack(z) { c.resume(with: $0) } }
            let all = fm.enumerator(at: o, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            guard let t = all.first(where: { $0.pathExtension == "txt" }) else { throw Miss(s: "leeres Archiv") }
            try same(try Data(contentsOf: t), try Data(contentsOf: moved), "Inhalt")
        }
        await check("Dateien: im Ordner suchen") {
            guard let f = d.contents(FilesContent.self).last else { throw Miss(s: "Dateien fehlt") }
            d.raise(f.windowID); key("f", .command); type("test ä 2"); try await until("Treffer") { find("Test ä 2.txt  ·  Ordner A", in: f) != nil }; key("Escape")
        }
        await check("Suche: Programm starten und rechnen") {
            d.toggleLauncher(); type("rech"); key("Enter"); try same(d.front is CalculatorContent, true, "Rechner vorn")
            type("3,5*2"); key("Enter"); key("c", .command); try same(UIPasteboard.general.string, "7", "Ergebnis"); key("Escape")
            d.requestClose(d.stack.front!.id)
            d.toggleLauncher(); type("12*12"); key("Enter"); try same(UIPasteboard.general.string, "144")
        }
        await check("Notizen: schreiben, automatisch gesichert") {
            d.open(.notes); key("n", .command); type("Einkauf"); key("Enter"); type("Milch"); await wait(1.2)
            try same(try? String(contentsOf: FileStore.documents.appendingPathComponent("Notizen/Einkauf.txt"), encoding: .utf8), "Einkauf\nMilch")
        }
        await check("Übersicht: anderes Fenster wählen") {
            let old = d.stack.front?.id; d.toggleOverview(); key("ArrowRight"); key("Enter"); if d.stack.front?.id == old { throw Miss(s: "Fenster nicht gewechselt") }
        }
        await check("Schreibtische: wechseln und Fenster mitnehmen") {
            guard let id = d.stack.front?.id else { throw Miss(s: "kein Fenster") }
            key("ArrowRight", .control); try same(d.stack.space, 1); if d.front != nil { throw Miss(s: "Schreibtisch 2 nicht leer") }
            key("ArrowLeft", .control); try same(d.stack.front?.id, id, "vorderstes"); key("ArrowRight", [.control, .shift]); try same(d.stack.front?.id, id, "mitgenommen")
            key("ArrowLeft", .control); if d.stack.front?.id == id { throw Miss(s: "Fenster noch auf 1") }
            d.raise(id); try same(d.stack.space, 1, "folgt dem Fenster"); key("ArrowLeft", [.control, .shift]); try same(d.stack.space, 0)
        }
        await check("Web-App: eigenes Fenster ohne Tabs") {
            d.launch(webApp: [base, "Probe"]); try await until("lädt", 40, { "\(web.url?.absoluteString ?? "-") \(web.isLoading)" }) { web.url != nil && !web.isLoading }
            try same(browser.title, "Probe"); let n = d.stack.windows.count; d.launch(webApp: [base, "Probe"]); try same(d.stack.windows.count, n, "Fenster")
            d.requestClose(d.stack.front!.id)
        }
        await check("Browser: Vorschlag aus dem Verlauf") {
            guard let id = d.stack.windows.last(where: { $0.app == "browser" })?.id else { throw Miss(s: "kein Browser") }
            d.raise(id); key("t", .command); await wait(0.2); key("l", .command); type("localh"); await wait(0.1)
            guard let h = find("Vorschläge", in: d.front), h.bounds.height >= 32 else { throw Miss(s: "keine Vorschläge") }
            key("ArrowDown"); key("Enter"); try await until("lädt", 15) { web.url?.host == "localhost" && !web.isLoading }; key("w", .command)
        }
        await check("Zwischenablage: älteren Text einfügen") {
            UIPasteboard.general.string = "erster"; await wait(0.1); UIPasteboard.general.string = "zweiter"; await wait(0.1)
            d.open(.editor); key("v", [.command, .shift]); key("ArrowDown"); key("ArrowDown"); key("Enter")
            guard let t = find("Text", in: d.front) as? UITextView else { throw Miss(s: "Textfeld fehlt") }
            try same(t.text, "erster"); key("z", .command); d.requestClose(d.stack.front!.id); if d.hasDialog { key("Escape") }
        }
        await check("Sitzung: sichern und wiederherstellen") {
            let n = d.stack.windows.count, data = d.save(); d.closeAll(); try same(d.stack.windows.count, 0)
            d.restore(data); try same(d.stack.windows.count, n)
            try await until("Browser lädt wieder", 20, { "\(d.stack.windows.map(\.app)) \(web.url?.path ?? "ohne Adresse") lädt \(web.isLoading)" }) { !web.isLoading && web.url != nil }
        }
        await speed()
        log("FERTIG")
        await wait(1); FileStore.changed()
        while true { log("LAGE \(Desk.shared.hasMonitor ? "Monitor" : "iPhone") Fenster \(d.stack.windows.count) Desktop \(Int(d.bounds.width))x\(Int(d.bounds.height)) Bildschirme \(UIScreen.screens.count) \(Desk.shared.phone?.monitorState ?? "")"); await wait(2) }
    }

    /// Wie lange dauert es, bis die Seite eine Bewegung oder eine Taste verarbeitet hat?
    private static func speed() async {
        guard let id = d.stack.windows.last(where: { $0.app == "browser" })?.id else { return }
        d.raise(id)
        do { try await load(); try await clickElement("name") } catch { log("FAIL Tempo: \(error)"); return }
        var move: [Double] = [], keys: [Double] = []
        let p = try? await point("para")
        for i in 0..<100 { Desk.shared.movePointer(to: CGPoint(x: (p?.x ?? 300) + CGFloat(i % 40), y: p?.y ?? 200)); while !browser.surface!.isIdle { await wait(0.0005) }; move.append(browser.surface!.lastLatency * 1000) }
        for _ in 0..<60 { d.text("a"); while !browser.surface!.isIdle { await wait(0.0005) }; keys.append(browser.surface!.lastLatency * 1000) }
        func q(_ a: [Double], _ f: Double) -> Double { a.sorted()[Int(Double(a.count - 1) * f)] }
        log(String(format: "MESSUNG Bewegung Median %.1f ms, 95 %% %.1f ms; Taste Median %.1f ms, 95 %% %.1f ms", q(move, 0.5), q(move, 0.95), q(keys, 0.5), q(keys, 0.95)))
    }
}
#endif
