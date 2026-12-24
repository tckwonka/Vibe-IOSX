// VibeDesk, Apache-2.0.
import UIKit
import WebKit

/// Eine Webseite, die sich ohne Beruehrungen bedienen laesst.
///
/// `bridge.js` stellt Zeiger und Tasten in der Seite nach. Alle Aufrufe laufen nacheinander, damit Klicks und Tasten
/// in der richtigen Reihenfolge ankommen. Aufgestaute Bewegungen werden zusammengefasst.
final class WebSurface: UIView, PointerTarget {
    static let world = WKContentWorld.world(name: "vibedesk")
    private(set) var webView: WKWebView
    private let caret = UIView(), marks = CAShapeLayer(), lentNote = UILabel()
    var onOpen: ((URL, _ background: Bool) -> Void)?
    var onFocusRequest: (() -> Void)?
    var onEditable: ((Bool) -> Void)?
    weak var desktop: DesktopView?
    /// PDF und Bilder zeigt iOS ohne JavaScript an, dann scrollen wir direkt.
    var isNativeDocument = false
    private(set) var isLent = false
    var isActive = false { didSet { if isActive != oldValue { isActive ? poll() : clearMarks() } } }

    init(configuration: WKWebViewConfiguration) {
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundColor = Theme.window
        lentNote.text = "Diese Seite ist gerade auf dem iPhone geöffnet."; lentNote.textColor = Theme.dim; lentNote.textAlignment = .center; lentNote.font = Theme.font(15)
        lentNote.isHidden = true
        caret.backgroundColor = Theme.accent; caret.isHidden = true; caret.isUserInteractionEnabled = false
        addSubview(lentNote); addSubview(webView)
        layer.addSublayer(marks); addSubview(caret)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.allowsLinkPreview = false
        if #available(iOS 16.4, *) { webView.isInspectable = true }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        lentNote.frame = bounds
        if !isLent { webView.frame = bounds }
        clearMarks()
    }

    // MARK: Aufs iPhone ausleihen

    /// Gibt die echte Seite an das iPhone, damit dort Beruehrungen, Passwoerter und Auswahlfenster gehen.
    func lend() -> WKWebView { isLent = true; lentNote.isHidden = false; clearMarks(); webView.scrollView.pinchGestureRecognizer?.isEnabled = true; return webView }
    func takeBack() {
        isLent = false; lentNote.isHidden = true
        webView.resignFirstResponder(); webView.removeFromSuperview()
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.scrollView.zoomScale = webView.scrollView.minimumZoomScale
        insertSubview(webView, aboveSubview: lentNote)
        setNeedsLayout()
    }

    // MARK: Warteschlange

    private struct Frame { var info: WKFrameInfo?; var origin = CGPoint.zero; var scale: CGFloat = 1 }
    private enum Job {
        case pointer(PointerEvent, CGPoint), wheel(CGPoint, CGPoint, Modifiers), key(KeyStroke, String?), text(String)
        case call(String, Any?, (([String: Any]) -> Void)?), poll, drop([[String: String]], CGPoint)
    }
    private var jobs: [Job] = [], running = false
    private(set) var frames: [String: WKFrameInfo] = [:]
    private var captured: Frame?
    /// Fuer Messungen: Dauer des letzten Auftrags
    private(set) var lastLatency: TimeInterval = 0
    var isIdle: Bool { jobs.isEmpty && !running }

    func register(frame id: String, _ info: WKFrameInfo) { if frames[id] == nil { frames[id] = info } }
    /// Neue Seite: Alles Alte gilt nicht mehr.
    func pageChanged() { frames = [:]; captured = nil; isNativeDocument = false; clearMarks(); onEditable?(false) }

    private func add(_ j: Job) {
        guard !isLent else { return }
        switch (j, jobs.last) {
        case let (.pointer(a, _), .pointer(b, _)?) where a.phase == .move && b.phase == .move: jobs[jobs.count - 1] = j
        case let (.wheel(d, p, m), .wheel(e, _, n)?) where m == n: jobs[jobs.count - 1] = .wheel(CGPoint(x: d.x + e.x, y: d.y + e.y), p, m)
        case (.poll, .some): return
        default: jobs.append(j)
        }
        if !running { running = true; Task { @MainActor in await run() } }
    }
    @MainActor private func run() async {
        while !jobs.isEmpty {
            let j = jobs.removeFirst(), t = CACurrentMediaTime()
            await perform(j)
            lastLatency = CACurrentMediaTime() - t
        }
        running = false
    }

    private var scale: CGFloat { max(0.05, webView.scrollView.zoomScale * webView.pageZoom) }

    /// Ruft eine Funktion der Bruecke. Haengt die Seite, geht es nach 3 Sekunden trotzdem weiter.
    @MainActor private func js(_ f: String, _ a: Any?, _ frame: Frame) async -> [String: Any] {
        await withCheckedContinuation { (c: CheckedContinuation<[String: Any], Never>) in
            var open = true
            let finish: ([String: Any]) -> Void = { r in if open { open = false; c.resume(returning: r) } }
            webView.callAsyncJavaScript("return globalThis.VD ? VD[f](a) : {}", arguments: ["f": f, "a": a ?? NSNull()], in: frame.info, in: Self.world) { r in
                switch r {
                case .success(let v): finish(v as? [String: Any] ?? [:])
                case .failure(let e): finish(["error": e.localizedDescription])
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { finish(["error": "timeout"]) }
        }
    }
    /// Reicht den Aufruf in verschachtelte Rahmen weiter, bis einer ihn selbst beantwortet.
    @MainActor private func descend(_ f: String, _ p: CGPoint, _ args: [String: Any], from start: Frame) async -> ([String: Any], Frame) {
        var frame = start
        for _ in 0..<8 {
            var a = args
            a["x"] = (p.x - frame.origin.x) / frame.scale; a["y"] = (p.y - frame.origin.y) / frame.scale
            let r = await js(f, a, frame)
            guard let sub = r["frame"] as? [String: Any] else { return (r, frame) }
            guard let inner = enter(sub, from: frame) else {
                if f == "wheel" { a["own"] = true; return (await js(f, a, frame), frame) }
                return ([:], frame)
            }
            frame = inner
        }
        return ([:], frame)
    }
    static func number(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat(truncating: $0) } }

    @MainActor private func perform(_ j: Job) async {
        switch j {
        case let .pointer(e, p):
            let q = CGPoint(x: p.x / scale, y: p.y / scale)
            let args: [String: Any] = ["t": e.phase.rawValue, "b": e.button.rawValue, "n": e.clicks, "m": e.modifiers.rawValue]
            let (r, frame) = await descend("pointer", q, args, from: captured ?? Frame())
            if e.phase == .down { captured = frame }
            if e.phase == .up { captured = nil }
            handle(r, frame)
        case let .wheel(d, p, m):
            if isNativeDocument { webView.scrollView.scrollBy(d); return }
            let q = CGPoint(x: p.x / scale, y: p.y / scale)
            let (r, frame) = await descend("wheel", q, ["dx": d.x / scale, "dy": d.y / scale, "m": m.rawValue], from: Frame())
            // Ganz am Rand eines Rahmens scrollt die Seite darum weiter
            if frame.info != nil, (r["done"] as? Bool) != true { _ = await js("wheel", ["x": q.x, "y": q.y, "dx": d.x / scale, "dy": d.y / scale, "m": m.rawValue, "own": true], Frame()) }
            if !caret.isHidden || marks.path != nil { await focused("state", nil) }
        case let .key(k, text):
            var a: [String: Any] = ["k": k.key, "c": k.code, "m": k.modifiers.rawValue, "r": k.isRepeat]
            if let text { a["x"] = text }
            await focused("key", a)
        case .text(let s): await focused("text", s)
        case let .call(f, a, done):
            let r = await focused(f, a) // nicht in den Aufruf ziehen: ohne `done` liefe es sonst gar nicht
            done?(r)
        case let .drop(list, p): _ = await descend("dropFiles", CGPoint(x: p.x / scale, y: p.y / scale), ["m": 0, "list": list], from: Frame())
        case .poll: await focused("state", nil)
        }
    }
    /// Ruft den Rahmen, der gerade den Fokus hat. Jede Seite nennt dafuer ihren aktiven Rahmen.
    @MainActor @discardableResult private func focused(_ f: String, _ a: Any?) async -> [String: Any] {
        var frame = Frame()
        for _ in 0..<8 {
            let r = await js(f, a, frame)
            guard let next = r["frame"] as? [String: Any] else { handle(r, frame); return r }
            guard let inner = enter(next, from: frame) else { return [:] }
            frame = inner
        }
        return [:]
    }
    private func enter(_ sub: [String: Any], from f: Frame) -> Frame? {
        guard let id = sub["id"] as? String, let info = frames[id] else { return nil }
        return Frame(info: info, origin: CGPoint(x: f.origin.x + (Self.number(sub["ox"]) ?? 0) * f.scale, y: f.origin.y + (Self.number(sub["oy"]) ?? 0) * f.scale), scale: f.scale * (Self.number(sub["k"]) ?? 1))
    }

    // MARK: Antworten der Seite

    private func rect(_ v: Any?, _ f: Frame) -> CGRect? {
        guard let a = v as? [Any], a.count == 4 else { return nil }
        let n = a.compactMap(Self.number)
        guard n.count == 4 else { return nil }
        let k = f.scale * scale
        return CGRect(x: f.origin.x * scale + n[0] * k, y: f.origin.y * scale + n[1] * k, width: max(n[2] * k, 1.5), height: n[3] * k)
    }
    private func handle(_ r: [String: Any], _ f: Frame) {
        if let c = r["cursor"] as? String { lastCursor = Self.cursor(c); desktop?.setCursor(lastCursor, from: self) }
        if r["editable"] != nil { showMarks(r, f) }
        if let s = r["open"] as? String, let u = URL(string: s) { onOpen?(u, true) }
        if let s = r["select"] as? [String: Any] { showSelect(s, f) }
        if let m = r["menu"] as? [String: Any] { showMenu(m) }
        if let x = r["file"] as? [String: Any] { pickFiles(multiple: x["multiple"] as? Bool ?? false) }
        if r["phone"] is String { desktop?.say("Dieses Feld geht nur per Berührung.", action: ("Auf dem iPhone öffnen", { [weak self] in if let self { Desk.shared.lendToPhone(self) } })) }
    }
    private static func cursor(_ s: String) -> Cursor {
        switch s {
        case "pointer": return .hand
        case "text", "vertical-text": return .text
        case "ew-resize", "col-resize", "e-resize", "w-resize": return .horizontal
        case "ns-resize", "row-resize", "n-resize", "s-resize": return .vertical
        case "nwse-resize", "nw-resize", "se-resize": return .diagonalDown
        case "nesw-resize", "ne-resize", "sw-resize": return .diagonalUp
        case "crosshair", "cell": return .cross
        case "move", "grab", "grabbing", "all-scroll": return .move
        case "none": return .none
        default: return .arrow
        }
    }
    private func showMarks(_ r: [String: Any], _ f: Frame) {
        let editable = r["editable"] as? Bool ?? false
        onEditable?(editable)
        guard isActive else { clearMarks(); return }
        if let c = rect(r["caret"], f) {
            if caret.isHidden || caret.frame != c {
                caret.frame = c; caret.isHidden = false
                let a = CAKeyframeAnimation(keyPath: "opacity")
                a.values = [1, 1, 0, 0]; a.keyTimes = [0, 0.55, 0.6, 1]; a.duration = 1.1; a.repeatCount = .infinity
                caret.layer.add(a, forKey: "blink")
            }
        } else { caret.isHidden = true }
        let rects = (r["rects"] as? [Any] ?? []).compactMap { rect($0, f) }
        let path = rects.isEmpty ? nil : UIBezierPath()
        for q in rects { path?.append(UIBezierPath(rect: q)) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        marks.fillColor = Theme.selection.resolvedColor(with: traitCollection).cgColor; marks.path = path?.cgPath
        CATransaction.commit()
        if !caret.isHidden || path != nil { schedulePoll() }
    }
    private func clearMarks() { caret.isHidden = true; marks.path = nil }
    private var pollPlanned = false
    /// Seiten verschieben Felder auch von selbst, deshalb schauen wir nach, solange etwas markiert ist.
    private func schedulePoll() {
        guard !pollPlanned else { return }
        pollPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.pollPlanned = false; if self?.isActive == true { self?.poll() } }
    }
    private func poll() { add(.poll) }

    private func showSelect(_ s: [String: Any], _ f: Frame) {
        guard let desktop, let r = rect([s["x"] ?? 0, s["y"] ?? 0, s["w"] ?? 0, 0], f) else { return }
        var items: [MenuItem] = [], group: String?
        for (i, x) in (s["items"] as? [[String: Any]] ?? []).enumerated() {
            let g = x["group"] as? String
            if g != group { if !items.isEmpty { items.append(.separator) }; if let g { items.append(MenuItem(title: g, isEnabled: false)) }; group = g }
            items.append(MenuItem(title: x["label"] as? String ?? "", isOn: x["on"] as? Bool ?? false, isEnabled: !(x["off"] as? Bool ?? false)) { [weak self] in self?.add(.call("choose", i, nil)) })
        }
        desktop.showMenu(items, at: convert(r.origin, to: desktop), minWidth: r.width)
    }
    private func showMenu(_ m: [String: Any]) {
        guard let desktop else { return }
        var items: [MenuItem] = []
        if let s = m["link"] as? String, let u = URL(string: s) {
            items += [MenuItem(title: "Link in neuem Tab öffnen") { [weak self] in self?.onOpen?(u, true) },
                      MenuItem(title: "Linkadresse kopieren") { UIPasteboard.general.string = s }, .separator]
        }
        if let s = m["image"] as? String, let u = URL(string: s), u.scheme?.hasPrefix("http") == true {
            items += [MenuItem(title: "Bild laden") { [weak self] in self?.download(u) }, MenuItem(title: "Bildadresse kopieren") { UIPasteboard.general.string = s }, .separator]
        }
        let text = m["text"] as? String ?? "", editable = m["editable"] as? Bool ?? false
        items += [MenuItem(title: "Kopieren", shortcut: "⌘C", isEnabled: !text.isEmpty) { [weak self] in self?.copy(cut: false) }]
        if editable { items += [MenuItem(title: "Ausschneiden", shortcut: "⌘X", isEnabled: !text.isEmpty) { [weak self] in self?.copy(cut: true) }, MenuItem(title: "Einfügen", shortcut: "⌘V") { [weak self] in self?.paste() }] }
        items += [.separator, MenuItem(title: "Zurück", isEnabled: webView.canGoBack) { [weak self] in self?.webView.goBack() },
                  MenuItem(title: "Neu laden", shortcut: "⌘R") { [weak self] in self?.webView.reload() },
                  MenuItem(title: "Auf dem iPhone bedienen") { [weak self] in if let self { Desk.shared.lendToPhone(self) } }]
        desktop.showMenu(items, at: desktop.pointer)
    }
    private func download(_ u: URL) { webView.startDownload(using: URLRequest(url: u)) { d in d.delegate = Downloads.shared } }
    private func pickFiles(multiple: Bool) {
        desktop?.open(.files, payload: ["pick": multiple ? "many" : "one"])
        (desktop?.front as? FilesContent)?.onPick = { [weak self] urls in
            guard let list = Self.package(urls) else { self?.desktop?.say("Über 60 MB bitte auf dem iPhone hochladen: Rechtsklick auf die Seite, „Auf dem iPhone bedienen“."); return }
            self?.add(.call("files", list, nil))
        }
    }

    // MARK: Eingabe

    func pointer(_ e: PointerEvent, at p: CGPoint) { if e.phase == .down { onFocusRequest?() }; add(.pointer(e, p)) }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor {
        guard let p else { lastCursor = .arrow; add(.call("pointer", ["t": "leave", "x": -1, "y": -1, "m": 0], nil)); return .arrow }
        add(.pointer(PointerEvent(phase: .move, location: p, modifiers: modifiers), p))
        return lastCursor // bis die Seite antwortet, gilt der letzte
    }
    private var lastCursor = Cursor.arrow
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool { add(.wheel(d, p, modifiers)); return true }

    func key(_ k: KeyStroke) {
        if isNativeDocument {
            let h = bounds.height * 0.85
            let d: CGFloat? = ["ArrowDown": 60, "ArrowUp": -60, "PageDown": h, "PageUp": -h, "Home": -1e7, "End": 1e7][k.key]
            if let d { webView.scrollView.scrollBy(CGPoint(x: 0, y: d)) }
            return
        }
        add(.key(k, nil))
    }
    /// Einzelne Zeichen gehen als Tasten an die Seite, damit auch Tastenkuerzel von Webseiten wirken. Laengerer Text (Diktat) am Stueck.
    func text(_ s: String, code: String = "") {
        if isNativeDocument { if s == " " { key(KeyStroke(key: "PageDown")) }; return }
        if s.count == 1 { add(.key(KeyStroke(key: s, code: code, modifiers: s != s.lowercased() ? .shift : []), s)) } else { add(.text(s)) }
    }
    func copy(cut: Bool) { add(.call("copy", cut, { r in if let s = r["text"] as? String, !s.isEmpty { UIPasteboard.general.string = s } })) }
    func paste() { if let s = UIPasteboard.general.string { add(.call("paste", s, nil)) } }
    /// Dateien aus dem Desktop auf die Seite fallen lassen.
    func drop(_ urls: [URL], at p: CGPoint) {
        guard let list = Self.package(urls) else { desktop?.say("Über 60 MB oder Ordner gehen so nicht."); return }
        add(.drop(list, p))
    }
    private static func package(_ urls: [URL]) -> [[String: String]]? {
        // Die Dateien wandern als Text durch den Speicher, deshalb eine Obergrenze
        let size = urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let list = urls.compactMap { u in (try? Data(contentsOf: u)).map { ["name": u.lastPathComponent, "type": FileStore.mime(u), "data": $0.base64EncodedString()] } }
        return size <= 60_000_000 && list.count == urls.count ? list : nil
    }
    func selectAll() { add(.call("selectAll", nil, nil)) }
}

/// Gemeinsame Einstellungen aller Webseiten.
final class WebHub: NSObject, WKScriptMessageHandler {
    static let shared = WebHub()
    private let surfaces = NSHashTable<WebSurface>.weakObjects()
    private(set) lazy var configuration: WKWebViewConfiguration = {
        let c = WKWebViewConfiguration(), u = c.userContentController
        func source(_ n: String) -> String { Bundle.main.url(forResource: n, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
        u.addUserScript(WKUserScript(source: source("bridge"), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: WebSurface.world))
        u.addUserScript(WKUserScript(source: source("page"), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        u.add(self, contentWorld: WebSurface.world, name: "vd")
        u.add(self, contentWorld: .page, name: "vdFull")
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.defaultWebpagePreferences.preferredContentMode = .desktop
        c.preferences.javaScriptCanOpenWindowsAutomatically = true
        c.applicationNameForUserAgent = "Version/27.0 Safari/605.1.15"
        return c
    }()
    /// Bekannte Werbe- und Trackingdienste, nur wenn eine fremde Seite sie einbindet.
    private static let ads = ["doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com", "googletagservices.com", "adnxs.com", "adsrvr.org", "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "rubiconproject.com", "pubmatic.com", "openx.net", "casalemedia.com", "smartadserver.com", "scorecardresearch.com", "amazon-adsystem.com", "moatads.com", "adform.net", "yieldlab.net", "teads.tv", "sharethrough.com", "3lift.com", "bidswitch.net", "hotjar.com", "quantserve.com", "ioam.de", "adition.com", "theadex.com", "advertising.com", "33across.com", "id5-sync.com", "demdex.net", "bluekai.com"]
    private var rules: WKContentRuleList?
    func updateRules() {
        let c = configuration.userContentController
        if let rules { c.remove(rules); self.rules = nil }
        guard Prefs.blocksAds else { return }
        let list = Self.ads.map { ["trigger": ["url-filter": "^https?://([^/]+\\.)?" + $0.replacingOccurrences(of: ".", with: "\\.") + "[/:]", "load-type": ["third-party"]], "action": ["type": "block"]] as [String: Any] }
        guard let d = try? JSONSerialization.data(withJSONObject: list), let s = String(data: d, encoding: .utf8) else { return }
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "werbung", encodedContentRuleList: s) { [weak self] r, e in
            guard let self, let r, Prefs.blocksAds else { if let e { print("Werbeliste: \(e)") }; return }
            self.rules = r; c.add(r)
        }
    }
    var onFullscreen: ((WKWebView, Bool) -> Void)?
    func add(_ s: WebSurface) { surfaces.add(s) }
    func surface(_ w: WKWebView?) -> WebSurface? { surfaces.allObjects.first { $0.webView === w } }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        if m.name == "vdFull", let w = m.webView { onFullscreen?(w, m.body as? Bool ?? false); return }
        if let id = (m.body as? [String: Any])?["frame"] as? String { surface(m.webView)?.register(frame: id, m.frameInfo) }
    }
}
