// VibeDesk, Apache-2.0.
import UIKit
import UniformTypeIdentifiers

/// Alle Programme. Ein weiteres braucht nur einen Eintrag hier und eine Unterklasse von `DeskContent`.
enum DeskApp: String {
    case browser, files, editor, notes, calculator, viewer, settings, webapp

    static let dock: [DeskApp] = [.browser, .files, .editor, .notes, .calculator, .settings]

    var name: String { ["browser": "Browser", "files": "Dateien", "editor": "Texte", "notes": "Notizen", "calculator": "Rechner", "webapp": "Web-App", "viewer": "Vorschau", "settings": "Einstellungen"][rawValue]! }
    var symbol: String { ["browser": "globe", "files": "folder.fill", "editor": "doc.text.fill", "notes": "note.text", "calculator": "plus.forwardslash.minus", "webapp": "app.badge", "viewer": "eye.fill", "settings": "gearshape.fill"][rawValue]! }
    var size: CGSize {
        switch self {
        case .browser, .webapp: return CGSize(width: 1180, height: 760)
        case .notes: return CGSize(width: 780, height: 540)
        case .calculator: return CGSize(width: 330, height: 460)
        case .files: return CGSize(width: 860, height: 540)
        case .editor: return CGSize(width: 760, height: 620)
        case .viewer: return CGSize(width: 900, height: 720)
        case .settings: return CGSize(width: 560, height: 600)
        }
    }
    func make(_ payload: [String: String]) -> DeskContent {
        switch self {
        case .browser, .webapp: return BrowserContent(payload)
        case .notes: return NotesContent(payload)
        case .calculator: return CalculatorContent()
        case .files: return FilesContent(payload)
        case .editor: return EditorContent(payload)
        case .viewer: return ViewerContent(payload)
        case .settings: return SettingsContent()
        }
    }
}

// MARK: Texteditor

final class EditorContent: DeskContent {
    private let area = DeskText(singleLine: false, font: Theme.font(15)), bar = UIView(), status = UILabel()
    private let search = DeskText(singleLine: true, font: Theme.font(13), hint: "Suchen")
    private var tools: UIStackView!
    private var url: URL?, encoding = String.Encoding.utf8, stamp: Date?
    private var isDirty = false { didSet { if isDirty != oldValue { refresh() } } }
    private var isSearching = false
    private var draftName: String

    init(_ p: [String: String]) {
        draftName = p["draft"] ?? UUID().uuidString
        super.init(frame: .zero)
        bar.backgroundColor = Theme.bar
        func b(_ s: String, _ n: String, _ a: @escaping () -> Void) -> DeskButton { DeskButton(symbol: s, name: n, action: a) }
        tools = UIStackView(row: [
            b("square.and.pencil", "Neuer Text") { [weak self] in self?.desktop?.open(.editor) },
            b("folder", "Öffnen") { [weak self] in self?.openPanel() },
            b("square.and.arrow.down", "Speichern") { [weak self] in self?.save() },
            b("arrow.uturn.backward", "Rückgängig") { [weak self] in self?.area.undo() },
            b("arrow.uturn.forward", "Wiederholen") { [weak self] in self?.area.redo() },
            b("magnifyingglass", "Suchen") { [weak self] in self?.toggleSearch() },
        ])
        status.font = Theme.font(12); status.textColor = Theme.dim; status.textAlignment = .right
        for v in [area, bar] { addSubview(v) }
        for v in [tools!, search, status] { bar.addSubview(v) }
        search.isHidden = true
        area.isActive = true
        area.view.accessibilityIdentifier = "Text"
        area.onChange = { [weak self] in self?.changed() }
        area.onFocusRequest = { [weak self] in self?.focus(search: false) }
        search.onFocusRequest = { [weak self] in self?.focus(search: true) }
        search.onSubmit = { [weak self] in self?.find(false) }
        if let s = p["path"], let u = FileStore.resolve(s) { load(u) }
        // Ungesichertes von der letzten Sitzung hat Vorrang vor der Datei
        if let s = try? String(contentsOf: draftURL, encoding: .utf8) { area.text = s; isDirty = true }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var draftURL: URL { FileStore.drafts.appendingPathComponent(draftName) }
    override var payload: [String: String] {
        writeDraft()
        var p = ["draft": draftName]
        if let url { p["path"] = FileStore.store(url) }
        return p
    }
    private func writeDraft() { if isDirty { try? area.text.write(to: draftURL, atomically: true, encoding: .utf8) } else { try? FileManager.default.removeItem(at: draftURL) } }
    private var draftTimer: Timer?
    private func changed() {
        isDirty = true; refreshStatus()
        draftTimer?.invalidate()
        draftTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.writeDraft() }
    }
    private func refresh() { title = (url?.lastPathComponent ?? "Ohne Titel") + (isDirty ? " (nicht gesichert)" : ""); refreshStatus() }
    private func refreshStatus() {
        let n = area.engine.text.length
        // Woerter zaehlen kostet bei grossen Dateien Zeit und waere bei jedem Tastendruck faellig
        status.text = n > 200_000 ? "\(n) Zeichen" : "\(area.text.split { $0.isWhitespace || $0.isNewline }.count) Wörter, \(area.text.count) Zeichen"
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 36)
        tools.frame = CGRect(x: 8, y: 4, width: 6 * 32, height: 28)
        search.frame = CGRect(x: 208, y: 4, width: min(260, max(60, bounds.width - 216)), height: 28)
        status.frame = CGRect(x: bounds.width - 212, y: 0, width: 200, height: 36); status.isHidden = bounds.width < (isSearching ? 690 : 430)
        area.frame = CGRect(x: 0, y: 36, width: bounds.width, height: bounds.height - 36)
    }
    override func focusChanged(_ f: Bool) { area.isActive = f && !isSearchFocused; search.isActive = f && isSearchFocused; if !f { writeDraft() } }
    private var isSearchFocused = false
    private func focus(search s: Bool) { isSearchFocused = s; area.isActive = !s; search.isActive = s }
    private func toggleSearch() {
        isSearching.toggle(); search.isHidden = !isSearching
        focus(search: isSearching); if isSearching { if let s = area.copied(), !s.contains("\n") { search.text = s }; search.selectAll() }
        setNeedsLayout()
    }
    private func find(_ back: Bool) {
        let e = area.engine
        guard let r = e.find(search.text, from: back ? e.selection.location : NSMaxRange(e.selection), backwards: back) else { desktop?.say("„\(search.text)“ kommt nicht vor."); return }
        area.select(r)
    }

    private func load(_ u: URL) {
        do {
            let size = (try u.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
            guard size < 20_000_000 else { throw FileStore.Problem("Die Datei ist zu groß für den Editor.") }
            let (s, e) = try FileStore.readText(u)
            url = u; encoding = e; stamp = FileStore.modified(u); area.text = s; isDirty = false
        } catch { DispatchQueue.main.async { [weak self] in self?.desktop?.ask("„\(u.lastPathComponent)“ lässt sich nicht öffnen", error.localizedDescription, buttons: ["OK"]) { _, _ in } } }
        refresh()
    }
    private func openPanel() {
        guard let f = desktop?.open(.files, payload: ["pick": "one"]) as? FilesContent else { return }
        f.onPick = { [weak self] u in if let u = u.first { self?.desktop?.open(.editor, payload: ["path": FileStore.store(u)]) } }
    }
    func save(as new: Bool = false, then: (() -> Void)? = nil) {
        if let url, !new {
            // Von anderer Stelle geaendert? Dann nicht still ersetzen
            if let now = FileStore.modified(url), let stamp, abs(now.timeIntervalSince(stamp)) > 0.01 {
                desktop?.ask("Datei wurde inzwischen geändert", "„\(url.lastPathComponent)“ hat auf dem iPhone einen neueren Stand.", buttons: ["Abbrechen", "Ersetzen", "Kopie sichern"]) { [weak self] i, _ in
                    if i == 1 { self?.write(url, then) } else if i == 2 { self?.write(FileStore.free(url.lastPathComponent, in: url.deletingLastPathComponent()), then) }
                }
            } else { write(url, then) }
            return
        }
        desktop?.ask("Text sichern", "Er landet unter „Dateien“ in „Dokumente“.", field: url?.lastPathComponent ?? "Ohne Titel.txt", buttons: ["Abbrechen", "Sichern"]) { [weak self] i, name in
            guard i == 1 else { return }
            var n = FileNames.sanitize(name); if (n as NSString).pathExtension.isEmpty { n += ".txt" }
            self?.write(FileStore.free(n, in: FileStore.documents), then)
        }
    }
    private func write(_ u: URL, _ then: (() -> Void)?) {
        do {
            // Passt der Text nicht mehr in die alte Kodierung, wird er als UTF-8 gesichert
            let data = area.text.data(using: encoding) ?? Data(area.text.utf8)
            try data.write(to: u, options: .atomic)
            url = u; stamp = FileStore.modified(u); isDirty = false; writeDraft(); refresh()
            FileStore.changed(); then?()
        } catch { desktop?.ask("Sichern fehlgeschlagen", error.localizedDescription, buttons: ["OK"]) { _, _ in } }
    }
    override func close(_ done: @escaping () -> Void) {
        guard isDirty, !(url == nil && area.text.isEmpty) else { done(); return }
        desktop?.ask("Änderungen sichern?", "„\(url?.lastPathComponent ?? "Ohne Titel")“ enthält ungesicherten Text.", buttons: ["Abbrechen", "Verwerfen", "Sichern"]) { [weak self] i, _ in
            if i == 1 { self?.isDirty = false; done() } else if i == 2 { self?.save(then: done) }
        }
    }
    override func closed() { draftTimer?.invalidate(); try? FileManager.default.removeItem(at: draftURL) }

    override var menus: [(title: String, items: [MenuItem])] {
        [("Datei", [MenuItem(title: "Öffnen …", shortcut: "⌘O") { [weak self] in self?.openPanel() }, MenuItem(title: "Sichern", shortcut: "⌘S") { [weak self] in self?.save() },
                    MenuItem(title: "Sichern unter …", shortcut: "⇧⌘S") { [weak self] in self?.save(as: true) }, MenuItem(title: "An iPhone-App senden …") { [weak self] in self?.share() }]),
         ("Bearbeiten", [MenuItem(title: "Rückgängig", shortcut: "⌘Z", isEnabled: area.engine.canUndo) { [weak self] in self?.area.undo() }, MenuItem(title: "Wiederholen", shortcut: "⇧⌘Z", isEnabled: area.engine.canRedo) { [weak self] in self?.area.redo() }, .separator,
                         MenuItem(title: "Ausschneiden", shortcut: "⌘X") { [weak self] in self?.copy(cut: true) }, MenuItem(title: "Kopieren", shortcut: "⌘C") { [weak self] in self?.copy(cut: false) },
                         MenuItem(title: "Einfügen", shortcut: "⌘V") { [weak self] in self?.paste() }, MenuItem(title: "Alles markieren", shortcut: "⌘A") { [weak self] in self?.area.selectAll() }, .separator,
                         MenuItem(title: "Suchen", shortcut: "⌘F") { [weak self] in self?.toggleSearch() }]),
         ("Ansicht", [MenuItem(title: "Größer", shortcut: "⌘+") { [weak self] in self?.zoom(1) }, MenuItem(title: "Kleiner", shortcut: "⌘-") { [weak self] in self?.zoom(-1) },
                      MenuItem(title: "Feste Zeichenbreite", isOn: isMono) { [weak self] in self?.isMono.toggle(); self?.zoom(0) }])]
    }
    private var isMono = false
    private func zoom(_ d: CGFloat) {
        let s = min(40, max(10, area.font.pointSize + d))
        area.font = isMono ? .monospacedSystemFont(ofSize: s, weight: .regular) : Theme.font(s)
    }
    private func share() { if let url, !isDirty { Desk.shared.share([url]) } else { Desk.shared.share([area.text]) } }

    override func key(_ k: KeyStroke) -> Bool {
        if k.isShortcut("s") { save(); return true }
        if k.isShortcut("s", shift: true) { save(as: true); return true }
        if k.isShortcut("o") { openPanel(); return true }
        if k.isShortcut("n") { desktop?.open(.editor); return true }
        if k.isShortcut("f") { toggleSearch(); return true }
        if k.isShortcut("g") { find(false); return true }
        if k.isShortcut("g", shift: true) { find(true); return true }
        if k.isCommand, k.key == "+" || k.key == "-" { zoom(k.key == "+" ? 1 : -1); return true }
        if k.key == "Escape", isSearching { toggleSearch(); return true }
        return (isSearchFocused ? search : area).key(k)
    }
    override func text(_ s: String) { (isSearchFocused ? search : area).insert(s) }
    override func copy(cut: Bool) { let t = isSearchFocused ? search : area; if let s = cut ? t.cut() : t.copied() { UIPasteboard.general.string = s } }
    override func paste() { if let s = UIPasteboard.general.string { (isSearchFocused ? search : area).insert(s, typing: false) } }
}

// MARK: Vorschau

/// PDF, Bilder, Office-Dateien, Audio und Video. iOS bringt die Anzeige dafuer mit.
final class ViewerContent: DeskContent {
    private let surface: WebSurface, url: URL?
    init(_ p: [String: String]) {
        surface = WebSurface(configuration: WebHub.shared.configuration)
        url = p["path"].flatMap(FileStore.resolve)
        super.init(frame: .zero)
        addSubview(surface); WebHub.shared.add(surface)
        guard let url else { title = "Vorschau"; return }
        title = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .audiovisualContent) == true || type?.conforms(to: .image) == true {
            // Eigene kleine Seite: Bild passend zum Fenster, Video mit Bedienung
            let tag = type!.conforms(to: .image) ? "<img src='\(Self.src(url))'>" : type!.conforms(to: .audio) ? "<audio controls autoplay src='\(Self.src(url))'></audio>" : "<video controls autoplay playsinline src='\(Self.src(url))'></video>"
            let page = FileStore.temporary.appendingPathComponent(UUID().uuidString + ".html")
            try? "<!doctype html><meta charset=utf-8><style>html,body{margin:0;height:100%;background:#1b1d20;display:grid;place-items:center;overflow:hidden}img,video{max-width:100vw;max-height:100vh;object-fit:contain}audio{width:80vw}</style>\(tag)".write(to: page, atomically: true, encoding: .utf8)
            surface.webView.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        } else {
            surface.isNativeDocument = type?.conforms(to: .html) != true
            surface.webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    private static func src(_ u: URL) -> String { u.absoluteString.replacingOccurrences(of: "'", with: "%27") }
    override var payload: [String: String] { url.map { ["path": FileStore.store($0)] } ?? [:] }
    override func layoutSubviews() { super.layoutSubviews(); surface.desktop = desktop; surface.frame = bounds }
    override func focusChanged(_ f: Bool) { surface.isActive = f }
    override var menus: [(title: String, items: [MenuItem])] {
        [("Datei", [MenuItem(title: "An iPhone-App senden …", isEnabled: url != nil) { [weak self] in if let u = self?.url { Desk.shared.share([u]) } }]),
         ("Ansicht", [MenuItem(title: "Größer", shortcut: "⌘+") { [weak self] in self?.zoom(1.2) }, MenuItem(title: "Kleiner", shortcut: "⌘-") { [weak self] in self?.zoom(1 / 1.2) }])]
    }
    private func zoom(_ f: CGFloat) {
        let s = surface.webView.scrollView
        if surface.isNativeDocument { s.setZoomScale(min(s.maximumZoomScale, max(s.minimumZoomScale, s.zoomScale * f)), animated: false) } else { surface.webView.pageZoom *= f }
    }
    override func key(_ k: KeyStroke) -> Bool {
        if k.isCommand, k.key == "+" || k.key == "-" { zoom(k.key == "+" ? 1.2 : 1 / 1.2); return true }
        if k.key == "Escape" { return false }
        surface.key(k); return true
    }
    override func text(_ s: String) { surface.text(s) }
    override func copy(cut: Bool) { surface.copy(cut: false) }
    override func closed() { surface.webView.loadHTMLString("", baseURL: nil) }
}

// MARK: Einstellungen

final class SettingsContent: DeskContent {
    private let scroll = UIScrollView(), stack = UIStackView()
    init() {
        super.init(frame: .zero)
        title = "Einstellungen"
        stack.axis = .vertical; stack.spacing = 10; stack.alignment = .fill
        addSubview(scroll); scroll.addSubview(stack)
        scroll.contentInsetAdjustmentBehavior = .never
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        if stack.arrangedSubviews.isEmpty { build() }
        scroll.frame = bounds
        let w = bounds.width - 44, h = stack.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        stack.frame = CGRect(x: 22, y: 18, width: w, height: h); scroll.contentSize = CGSize(width: bounds.width, height: h + 40)
    }
    private func rebuild() { stack.arrangedSubviews.forEach { $0.removeFromSuperview() }; setNeedsLayout() }
    private func head(_ s: String) {
        let l = UILabel(); l.text = s; l.font = Theme.font(15, .semibold); l.textColor = Theme.text
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(22, after: last) }
        stack.addArrangedSubview(l)
    }
    private func row(_ s: String, _ v: [UIView]) {
        let l = UILabel(); l.text = s; l.font = Theme.font(13); l.textColor = Theme.text
        stack.addArrangedSubview(UIStackView(row: [l, .spacer] + v))
    }
    private func note(_ s: String) { let l = UILabel(); l.text = s; l.font = Theme.font(12); l.textColor = Theme.dim; l.numberOfLines = 0; stack.addArrangedSubview(l) }
    private func choice(_ names: [String], _ on: Int, _ set: @escaping (Int) -> Void) -> [UIView] {
        names.enumerated().map { i, n in
            let b = DeskButton(title: n) { [weak self] in set(i); self?.desktop?.applySettings(); self?.rebuild() }
            b.isOn = i == on
            return b
        }
    }
    private func build() {
        head("Aussehen")
        row("Farben", choice(["Wie iPhone", "Hell", "Dunkel"], Prefs.style) { Prefs.style = $0 })
        row("Hintergrund", choice(Theme.wallpapers.map(\.name), Prefs.wallpaper) { Prefs.wallpaper = $0 })
        let sizes = [1, 1.25, 1.5, 2]
        row("Größe am Monitor", choice(["100 %", "125 %", "150 %", "200 %"], sizes.firstIndex(of: Prefs.scale) ?? 0) { Prefs.scale = sizes[$0]; Desk.shared.layoutHost() })
        head("Maus und Trackpad")
        let s = SliderView(Prefs.speed, in: 0.5...3); s.onChange = { v, _ in Prefs.speed = v }
        row("Zeigertempo", [s])
        row("Scrollen", choice(["Wie iPhone", "Wie am PC"], Prefs.naturalScroll ? 0 : 1) { Prefs.naturalScroll = $0 == 0 })
        note("Bleibt eine Maus ohne Wirkung, schalte auf dem iPhone unter Bedienungshilfen, Tippen, „AssistiveTouch“ ein.")
        head("Browser")
        row("Suche mit", choice(Address.Engine.allCases.map(\.rawValue), Address.Engine.allCases.firstIndex(of: Prefs.engine) ?? 0) { Prefs.engine = Address.Engine.allCases[$0] })
        row("Werbung und Tracker", choice(["Blockieren", "Zulassen"], Prefs.blocksAds ? 0 : 1) { Prefs.blocksAds = $0 == 0; WebHub.shared.updateRules() })
        note("Kleine eingebaute Liste. Zeigt eine Seite deshalb etwas nicht, schalte sie hier ab und lade neu.")
        row("Cookies, Anmeldungen und Zwischenspeicher", [DeskButton(title: "Löschen …") { [weak self] in
            self?.desktop?.ask("Browserdaten löschen?", "Du wirst überall abgemeldet. Der Verlauf wird geleert. Dateien und Lesezeichen bleiben.", buttons: ["Abbrechen", "Löschen"]) { i, _ in if i == 1 { BrowserContent.clearData { [weak self] in self?.desktop?.say("Browserdaten gelöscht.") } } }
        }])
        head("Gut zu wissen")
        note("Andere iPhone-Apps kann iOS hier nicht anzeigen. Wechselst du auf dem iPhone die App, zeigt der Monitor so lange das iPhone. Fenster und Texte sind danach wieder da.")
        note("Kopierter Text gilt überall, auch in anderen iPhone-Apps. Fragt iOS beim Einfügen nach, kannst du das in den iPhone-Einstellungen unter VibeDesk dauerhaft erlauben.")
        note("Fenster: ⌃⌥ und Pfeile zum Anordnen, ⌥Tab zum Wechseln, ⌃↑ Übersicht, ⌃⌘F Vollbild. ⌃Leertaste oder ⌥Leertaste öffnet die Suche. Mit einer PC-Tastatur geht Strg statt Befehl.")
        note("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · Apache-2.0")
    }
    override func traitCollectionDidChange(_ t: UITraitCollection?) { super.traitCollectionDidChange(t) }
    override func key(_ k: KeyStroke) -> Bool {
        guard k.key.hasPrefix("Arrow") else { return false }
        return scroll.scrollBy(CGPoint(x: 0, y: k.key == "ArrowDown" ? 40 : k.key == "ArrowUp" ? -40 : 0))
    }
}
extension SettingsContent: PointerTarget {
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool { scroll.scrollBy(d); return true }
}
