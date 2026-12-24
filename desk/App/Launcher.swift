// VibeDesk, Apache-2.0.
import UIKit

/// Suchfeld fuer alles: Programme, offene Fenster, Lesezeichen, Dateien, Rechnen, Websuche. ⌃Leertaste oder ⌥Leertaste.
final class LauncherView: UIView, PointerTarget {
    private struct Hit { var row: DeskList.Row; var score: Int; var run: () -> Void }
    private let card = UIView(), field = DeskText(singleLine: true, font: Theme.font(19), hint: "Programme, Dateien, Web oder Rechnung"), list = DeskList(rowHeight: 34)
    private weak var desktop: DesktopView?
    private var hits: [Hit] = [], files: [URL]?
    var onClose: () -> Void = {}

    init(_ d: DesktopView) {
        desktop = d
        super.init(frame: .zero)
        accessibilityIdentifier = "Suche"
        card.backgroundColor = Theme.window; card.layer.cornerRadius = 14; card.layer.cornerCurve = .continuous; card.shadow(26, 0.4)
        field.backgroundColor = .clear; field.isActive = true
        field.onChange = { [weak self] in self?.update() }
        list.opensOnClick = true
        list.onOpen = { [weak self] i in self?.run(i) }
        addSubview(card); card.addSubview(field); card.addSubview(list)
        // Dateinamen einmal im Hintergrund einlesen, damit das Tippen fluessig bleibt
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found: [URL] = []
            let e = FileManager.default.enumerator(at: FileStore.documents, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            while let u = e?.nextObject() as? URL, found.count < 20_000 { found.append(u) }
            DispatchQueue.main.async { self?.files = found; self?.update() }
        }
        update()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = min(620, bounds.width - 30), rows = CGFloat(min(9, hits.count)) * 34
        card.frame = CGRect(x: ((bounds.width - w) / 2).rounded(), y: (bounds.height * 0.16).rounded(), width: w, height: 54 + (rows > 0 ? rows + 8 : 0))
        field.frame = CGRect(x: 8, y: 7, width: w - 16, height: 40)
        list.frame = CGRect(x: 0, y: 54, width: w, height: rows)
    }

    private func update() {
        guard let d = desktop else { return }
        let q = field.text.trimmingCharacters(in: .whitespaces)
        var h: [Hit] = []
        func add(_ title: String, _ symbol: String, _ kind: String, bonus: Int, _ run: @escaping () -> Void) {
            if let s = Match.score(q, title) { h.append(Hit(row: DeskList.Row(symbol: symbol, title: title, detail: kind), score: s + bonus, run: run)) }
        }
        for a in DeskApp.dock { add(a.name, a.symbol, "Programm", bonus: 9) { d.launch(a) } }
        for a in Prefs.webApps { add(a[1], "app.badge", "Web-App", bonus: 8) { d.launch(webApp: a) } }
        for (id, title) in d.windowTitles where !q.isEmpty { add(title, "macwindow", "Fenster", bonus: 6) { d.raise(id) } }
        if !q.isEmpty {
            for b in Prefs.bookmarks { add(b[1], "star", "Lesezeichen", bonus: 4) { d.browse(b[0]) } }
            for b in Prefs.history where !Prefs.bookmarks.contains(where: { $0.first == b[0] }) { add(b[1].isEmpty ? b[0] : b[1], "clock", "Verlauf", bonus: 2) { d.browse(b[0]) } }
            for u in files ?? [] { add(u.lastPathComponent, u.hasDirectoryPath ? "folder" : "doc", "Datei", bonus: 0) { if u.hasDirectoryPath { d.open(.files, payload: ["path": FileStore.store(u)]) } else { FilesContent.open(u, in: d) } } }
        }
        h.sort { $0.score > $1.score }
        h = Array(h.prefix(8))
        if Calculator.looksLikeMath(q), let v = Calculator.evaluate(q) {
            let s = Calculator.format(v)
            h.insert(Hit(row: DeskList.Row(symbol: "equal.circle", title: s, detail: "Kopieren"), score: 999) { UIPasteboard.general.string = s; d.say("\(s) kopiert.") }, at: 0)
        }
        if !q.isEmpty, let u = Address.url(from: q, engine: Prefs.engine) {
            let isSearch = u.absoluteString.hasPrefix(Prefs.engine.base)
            h.append(Hit(row: DeskList.Row(symbol: isSearch ? "magnifyingglass" : "globe", title: isSearch ? "„\(q)“ im Web suchen" : Address.display(u)), score: 0) { d.browse(u.absoluteString) })
        }
        hits = h; list.rows = h.map(\.row); list.pick(h.isEmpty ? [] : [0], notify: false)
        setNeedsLayout()
    }
    private func run(_ i: Int) { guard let h = hits[safe: i] else { return }; onClose(); h.run() }
    func key(_ k: KeyStroke) {
        switch k.key {
        case "Escape": onClose()
        case "Enter": run(list.picked.first ?? 0)
        case "ArrowUp", "ArrowDown": _ = list.key(k)
        default:
            if k.isShortcut("v") { if let s = UIPasteboard.general.string { field.insert(s) } } else { _ = field.key(k) }
        }
    }
    func text(_ s: String) { field.insert(s) }
    func pointer(_ e: PointerEvent, at p: CGPoint) { if e.phase == .down, !card.frame.contains(p) { onClose() } }
}

/// Alle Fenster nebeneinander. ⌃↑, F3 oder das Menue "Fenster".
final class OverviewView: UIView, PointerTarget {
    private let tiles: [(id: UUID, view: UIView, label: UILabel)]
    private var picked = 0
    var onPick: (UUID?) -> Void = { _ in }

    /// `shots` sind Momentaufnahmen, die Fenster selbst bleiben unberuehrt.
    init(_ shots: [(id: UUID, title: String, view: UIView)]) {
        tiles = shots.map { s in
            let l = UILabel(); l.text = s.title; l.font = Theme.font(13, .medium); l.textColor = .white; l.textAlignment = .center; l.lineBreakMode = .byTruncatingMiddle
            return (s.id, s.view, l)
        }
        super.init(frame: .zero)
        accessibilityIdentifier = "Übersicht"
        backgroundColor = UIColor.black.withAlphaComponent(0.55)
        for t in tiles { t.view.layer.cornerRadius = 8; t.view.clipsToBounds = true; t.view.layer.borderColor = UIColor.white.cgColor; addSubview(t.view); addSubview(t.label) }
        mark()
    }
    required init?(coder: NSCoder) { fatalError() }
    private var columns: Int { max(1, Int(ceil(sqrt(Double(tiles.count) * Double(max(1, bounds.width) / max(1, bounds.height)) / 1.4)))) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let c = columns, r = Int(ceil(Double(tiles.count) / Double(c))), w = (bounds.width - 40) / CGFloat(c), h = (bounds.height - 70) / CGFloat(max(1, r))
        for (i, t) in tiles.enumerated() {
            let size = t.view.bounds.size, cell = CGRect(x: 20 + CGFloat(i % c) * w, y: 40 + CGFloat(i / c) * h, width: w, height: h)
            let k = min((w - 30) / max(1, size.width), (h - 50) / max(1, size.height), 1)
            t.view.transform = CGAffineTransform(scaleX: k, y: k)
            t.view.center = CGPoint(x: cell.midX, y: cell.midY - 10)
            t.label.frame = CGRect(x: cell.minX + 10, y: cell.midY - 10 + size.height * k / 2 + 4, width: w - 20, height: 20)
        }
    }
    private func mark() { for (i, t) in tiles.enumerated() { t.view.layer.borderWidth = i == picked ? 5 : 0; t.label.alpha = i == picked ? 1 : 0.75 } }
    private func tile(at p: CGPoint) -> Int? { tiles.firstIndex { $0.view.frame.contains(p) } }
    func pointer(_ e: PointerEvent, at p: CGPoint) { if e.phase == .up { onPick(tile(at: p).map { tiles[$0].id }) } }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor { if let i = p.flatMap(tile(at:)) { picked = i; mark() }; return .arrow }
    func key(_ k: KeyStroke) {
        let step = ["ArrowLeft": -1, "ArrowRight": 1, "Tab": k.modifiers.contains(.shift) ? -1 : 1, "ArrowUp": -columns, "ArrowDown": columns][k.key]
        if let step { picked = (picked + step + tiles.count) % max(1, tiles.count); mark() }
        else if k.key == "Enter" { onPick(tiles[safe: picked]?.id) } else { onPick(nil) }
    }
}
