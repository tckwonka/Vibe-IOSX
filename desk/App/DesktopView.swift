// VibeDesk, Apache-2.0.
import UIKit

/// Der ganze Desktop. Es gibt genau einen; er wandert beim An- und Abstecken zwischen Monitor und iPhone.
final class DesktopView: UIView {
    static let menuBar: CGFloat = 28, dockHeight: CGFloat = 58

    private(set) var stack = WindowStack()
    private var views: [UUID: WindowView] = [:]
    private let wallpaper = CAGradientLayer(), windowLayer = UIView(), snap = UIView()
    private let bar = UIView(), dock = UIView(), clock = UILabel(), battery = UILabel()
    private var barButtons: [DeskButton] = [], dockButtons: [(app: String, button: DeskButton, dot: UIView)] = []
    private let overlay = PassView(), pointerView = PointerView()
    private var launcher: LauncherView?, overview: OverviewView?, carried: (urls: [URL], label: UIView)?
    private var menu: MenuView?, dialog: DialogView?, toast: UIView?
    private var capture: PointerTarget?, hovered: PointerTarget?
    private(set) var pointer = CGPoint(x: 400, y: 300)
    private var fullscreen: UUID?
    private var timer: Timer?
    /// Meldet dem iPhone, dass vorn etwas anderes liegt.
    var onFrontChange: (() -> Void)?
    var showsPointer = true { didSet { pointerView.isHidden = !showsPointer } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.addSublayer(wallpaper)
        snap.backgroundColor = UIColor.white.withAlphaComponent(0.22); snap.layer.cornerRadius = 10; snap.isHidden = true
        snap.layer.borderWidth = 2; snap.layer.borderColor = UIColor.white.withAlphaComponent(0.6).cgColor
        bar.backgroundColor = Theme.bar.withAlphaComponent(0.94)
        dock.backgroundColor = Theme.bar.withAlphaComponent(0.92); dock.layer.cornerRadius = 15; dock.layer.cornerCurve = .continuous; dock.shadow(12, 0.25)
        for l in [clock, battery] { l.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium); l.textColor = Theme.text; l.textAlignment = .right; bar.addSubview(l) }
        for v in [windowLayer, snap, dock, bar, overlay, pointerView] { addSubview(v) }
        pointerView.isUserInteractionEnabled = false; snap.isUserInteractionEnabled = false
        UIDevice.current.isBatteryMonitoringEnabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        tick(); applySettings(); rebuildBar(); rebuildDock()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Aussehen

    var area: CGRect { CGRect(x: 0, y: Self.menuBar, width: bounds.width, height: max(200, bounds.height - Self.menuBar - Self.dockHeight - 8)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        wallpaper.frame = bounds
        CATransaction.commit()
        windowLayer.frame = bounds; overlay.frame = bounds
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.menuBar)
        clock.frame = CGRect(x: bounds.width - 162, y: 0, width: 150, height: Self.menuBar)
        battery.frame = CGRect(x: bounds.width - 230, y: 0, width: 60, height: Self.menuBar)
        fitBar()
        let step: CGFloat = 52, w = CGFloat(dockButtons.count) * step + 12
        dock.frame = CGRect(x: ((bounds.width - w) / 2).rounded(), y: bounds.height - Self.dockHeight - 4, width: w, height: Self.dockHeight)
        for (i, d) in dockButtons.enumerated() {
            d.button.frame = CGRect(x: 8 + CGFloat(i) * step, y: 5, width: 48, height: 44)
            d.dot.frame = CGRect(x: d.button.frame.midX - 2, y: 51, width: 4, height: 4)
        }
        for w in stack.windows where w.tile == nil { stack.update(w.id) { $0.frame = WindowStack.fit($0.frame, in: area) } }
        dismissMenu(); arrange()
        dialog?.frame = bounds; launcher?.frame = bounds; overview?.frame = bounds
        setPointer(CGPoint(x: min(pointer.x, bounds.width - 1), y: min(pointer.y, bounds.height - 1)))
    }
    func applySettings() {
        let w = Theme.wallpapers[Prefs.wallpaper]
        wallpaper.colors = w.colors.map { UIColor(rgb: $0).cgColor }
        wallpaper.startPoint = CGPoint(x: 0.1, y: 0); wallpaper.endPoint = CGPoint(x: 0.9, y: 1)
        overrideUserInterfaceStyle = [.unspecified, .light, .dark][min(2, max(0, Prefs.style))]
    }
    private func tick() {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE d. MMM  HH:mm"
        clock.text = f.string(from: Date())
        let level = UIDevice.current.batteryLevel
        battery.text = level < 0 ? "" : "\(Int((level * 100).rounded())) %"
        battery.textColor = level >= 0 && level < 0.2 && UIDevice.current.batteryState == .unplugged ? Theme.danger : Theme.text
    }

    // MARK: Fenster

    var front: DeskContent? { stack.front.flatMap { views[$0.id]?.content } }
    func contents<T: DeskContent>(_ type: T.Type) -> [T] { stack.windows.compactMap { views[$0.id]?.content as? T } }

    @discardableResult
    func open(_ app: DeskApp, payload: [String: String] = [:]) -> DeskContent {
        let s = stack.open(app.rawValue, size: app.size, in: area, payload: payload)
        return show(s, app)
    }
    @discardableResult
    private func show(_ s: WindowState, _ app: DeskApp) -> DeskContent {
        let content = app.make(s.payload), v = WindowView(id: s.id, content: content, desktop: self)
        views[s.id] = v
        windowLayer.addSubview(v)
        v.refreshTitle(); arrange(); focusFront()
        return content
    }
    /// Klick im Dock: vorhandenes Fenster nach vorn, sonst ein neues. Liegt es schon vorn, wird es abgelegt.
    func launch(_ app: DeskApp) {
        let mine = stack.windows.filter { $0.app == app.rawValue }
        guard let last = mine.last else { open(app); return }
        if stack.front?.id == last.id { minimize(last.id) } else { raise(last.id) }
    }
    func raise(_ id: UUID) { stack.raise(id); if let v = views[id] { windowLayer.bringSubviewToFront(v) }; arrange(); focusFront() }
    func minimize(_ id: UUID) { if fullscreen == id { setFullscreen(id, false) }; stack.minimize(id); arrange(); focusFront() }
    func requestClose(_ id: UUID) {
        guard let v = views[id] else { return }
        v.content.close { [weak self] in
            guard let self, self.views.removeValue(forKey: id) != nil else { return }
            if self.fullscreen == id { self.fullscreen = nil }
            v.removeFromSuperview(); self.stack.close(id); v.content.closed()
            self.arrange(); self.focusFront()
        }
    }
    func toggleZoom(_ id: UUID) { stack.setTile(id, stack[id]?.tile == .full ? nil : .full); arrange() }
    func tile(_ id: UUID, _ t: Tile?) { stack.setTile(id, t); arrange() }
    func untile(_ id: UUID) -> CGRect? {
        guard let w = stack[id], w.tile != nil else { return nil }
        stack.setTile(id, nil)
        return w.frame
    }
    func setFullscreen(_ id: UUID, _ on: Bool) {
        guard let v = views[id], (fullscreen == id) != on else { return }
        fullscreen = on ? id : nil; v.isFullscreen = on
        bar.isHidden = on; dock.isHidden = on
        arrange()
    }
    func toggleFullscreen(_ id: UUID) { setFullscreen(id, fullscreen != id) }

    func drag(_ id: UUID, from f: CGRect, by d: CGPoint, edges: Edges, pointer: CGPoint) {
        if edges.isEmpty {
            stack.update(id) { $0.frame = WindowStack.move(f, by: d, in: area) }
            let t = Tile.target(at: pointer, in: CGRect(x: 0, y: Self.menuBar, width: bounds.width, height: bounds.height - Self.menuBar))
            snap.isHidden = t == nil
            if let t { snap.frame = t.frame(in: area).insetBy(dx: 6, dy: 6) }
        } else {
            stack.update(id) { $0.tile = nil; $0.frame = WindowStack.resize(f, edges, by: d, in: area) }
        }
        views[id]?.frame = stack.frame(of: id, in: area)
    }
    func drop(_ id: UUID, moved: Bool, pointer: CGPoint) {
        snap.isHidden = true
        if moved, let t = Tile.target(at: pointer, in: CGRect(x: 0, y: Self.menuBar, width: bounds.width, height: bounds.height - Self.menuBar)) { stack.setTile(id, t) }
        arrange()
    }
    private func arrange() {
        for w in stack.windows {
            guard let v = views[w.id] else { continue }
            v.isHidden = !stack.isVisible(w)
            let f = fullscreen == w.id ? bounds : stack.frame(of: w.id, in: area)
            if v.frame != f { v.frame = f }
        }
        for d in dockButtons { d.dot.isHidden = !stack.windows.contains { dockKey($0) == d.app } }
    }
    private func focusFront() {
        let f = stack.front?.id
        for (id, v) in views where id != f { v.isFront = false }
        if let f { views[f]?.isFront = true }
        rebuildBar(); onFrontChange?()
    }
    func contentChanged(_ c: DeskContent) { views[c.windowID]?.refreshTitle(); if c === front { onFrontChange?() } }

    func tileItems(_ id: UUID) -> [MenuItem] {
        let t = stack[id]?.tile
        func item(_ s: String, _ x: Tile, _ k: String = "") -> MenuItem { MenuItem(title: s, shortcut: k, isOn: t == x) { [weak self] in self?.tile(id, x) } }
        return [item("Linke Hälfte", .left, "⌃⌥←"), item("Rechte Hälfte", .right, "⌃⌥→"), item("Maximieren", .full, "⌃⌥↑"),
                MenuItem(title: "Frei", shortcut: "⌃⌥↓", isOn: t == nil) { [weak self] in self?.tile(id, nil) }, .separator,
                item("Oben links", .topLeft), item("Oben rechts", .topRight), item("Unten links", .bottomLeft), item("Unten rechts", .bottomRight)]
    }

    // MARK: Leiste und Dock

    /// Auf dem iPhone reicht der Platz oft nicht. Uhr und Akku stehen dort ohnehin ueber dem Desktop.
    private func fitBar() {
        let end = (barButtons.last?.frame.maxX ?? 0) + 8
        clock.isHidden = end > clock.frame.minX + 30; battery.isHidden = end > battery.frame.minX
    }
    private func rebuildBar() {
        defer { fitBar() }
        barButtons.forEach { $0.removeFromSuperview() }
        barButtons = []
        var x: CGFloat = 6
        func add(_ title: String, bold: Bool = false, _ items: @escaping () -> [MenuItem]) {
            let b = DeskButton(title: title, size: 13)
            b.action = { [weak self, weak b] in if let b { self?.showMenu(items(), below: b) } }
            let w = b.intrinsicContentSize.width
            b.frame = CGRect(x: x, y: 1, width: w, height: 26); x += w
            bar.addSubview(b); barButtons.append(b)
        }
        add("VibeDesk") { [weak self] in self?.systemMenu() ?? [] }
        defer { add("Schreibtisch \(stack.space + 1)") { [weak self] in self?.spaceMenu() ?? [] } }
        guard let f = stack.front, let app = DeskApp(rawValue: f.app) else { return }
        add(app.name) { [weak self] in self?.appMenu(app, f.id) ?? [] }
        for (i, m) in (front?.menus ?? []).enumerated() { add(m.title) { [weak self] in self?.front?.menus[safe: i]?.items ?? [] } }
        add("Fenster") { [weak self] in self?.windowMenu(f.id) ?? [] }
    }
    private func systemMenu() -> [MenuItem] {
        [MenuItem(title: "Suchen …", shortcut: "⌃Leertaste") { [weak self] in self?.toggleLauncher() },
         MenuItem(title: "Alle Fenster zeigen", shortcut: "⌃↑") { [weak self] in self?.toggleOverview() },
         MenuItem(title: "Zuletzt Kopiertes", shortcut: "⇧⌘V") { [weak self] in DispatchQueue.main.async { self?.showClips() } },
         MenuItem(title: "Bildschirmfoto") { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self?.screenshot() } }, .separator,
         MenuItem(title: "Einstellungen …") { [weak self] in self?.launchSingle(.settings) },
         MenuItem(title: "Alle Fenster ablegen") { [weak self] in guard let self else { return }; for w in self.stack.windows where self.stack.isHere(w) { self.minimize(w.id) } }]
    }
    private func spaceMenu() -> [MenuItem] {
        let all = 0..<WindowStack.spaces
        func count(_ i: Int) -> String { let n = stack.windows.filter { ($0.space ?? 0) == i }.count; return n == 0 ? "leer" : n == 1 ? "1 Fenster" : "\(n) Fenster" }
        var m = all.map { i in MenuItem(title: "Schreibtisch \(i + 1)", shortcut: count(i), isOn: i == stack.space) { [weak self] in self?.showSpace(i) } }
        if let f = stack.front { m += [.separator] + all.filter { $0 != stack.space }.map { i in MenuItem(title: "Fenster auf Schreibtisch \(i + 1) legen") { [weak self] in self?.showSpace(i, taking: f.id) } } }
        return m
    }
    /// Wechselt den Schreibtisch, auf Wunsch mit einem Fenster im Gepaeck.
    func showSpace(_ i: Int, taking id: UUID? = nil) {
        if let fullscreen { setFullscreen(fullscreen, false) }
        if let id { stack.move(id, to: i); if let v = views[id] { windowLayer.bringSubviewToFront(v) } } else { stack.space = i }
        arrange(); focusFront()
    }
    private func appMenu(_ app: DeskApp, _ id: UUID) -> [MenuItem] {
        [MenuItem(title: "Neues Fenster", isEnabled: app != .settings) { [weak self] in self?.open(app) },
         MenuItem(title: "Fenster schließen", shortcut: "⌥W") { [weak self] in self?.requestClose(id) }]
    }
    private func windowMenu(_ id: UUID) -> [MenuItem] {
        var m = tileItems(id)
        m += [.separator, MenuItem(title: "Vollbild", shortcut: "⌃⌘F") { [weak self] in self?.toggleFullscreen(id) },
              MenuItem(title: "Ablegen", shortcut: "⌘M") { [weak self] in self?.minimize(id) }, .separator]
        for w in stack.windows.reversed() {
            m.append(MenuItem(title: views[w.id]?.content.title ?? w.app, isOn: w.id == id) { [weak self] in self?.raise(w.id) })
        }
        return m
    }
    private func dockMenu(_ app: DeskApp, _ b: DeskButton) {
        var m = stack.windows.filter { $0.app == app.rawValue }.map { w in MenuItem(title: views[w.id]?.content.title ?? "") { [weak self] in self?.raise(w.id) } }
        if !m.isEmpty { m.append(.separator) }
        m.append(MenuItem(title: "Neues Fenster", isEnabled: app != .settings || m.isEmpty) { [weak self] in self?.open(app) })
        showMenu(m, below: b)
    }
    func launchSingle(_ app: DeskApp) { if let w = stack.windows.last(where: { $0.app == app.rawValue }) { raise(w.id) } else { open(app) } }

    // MARK: Dock, Suche, Uebersicht

    /// Web-Apps haben je Adresse einen eigenen Platz.
    private func dockKey(_ w: WindowState) -> String { w.app == DeskApp.webapp.rawValue ? w.payload["home"] ?? "" : w.app }
    func rebuildDock() {
        dockButtons.forEach { $0.button.removeFromSuperview(); $0.dot.removeFromSuperview() }
        dockButtons = []
        func add(_ key: String, _ b: DeskButton) {
            let dot = UIView()
            dot.backgroundColor = Theme.accent; dot.layer.cornerRadius = 2; dot.isHidden = true
            dock.addSubview(b); dock.addSubview(dot); dockButtons.append((key, b, dot))
        }
        let search = DeskButton(symbol: "magnifyingglass", name: "Suche öffnen", size: 19)
        search.action = { [weak self] in self?.toggleLauncher() }
        add("suche", search)
        for app in DeskApp.dock {
            let b = DeskButton(symbol: app.symbol, name: app.name, size: 21)
            b.action = { [weak self] in self?.launch(app) }
            b.secondary = { [weak self, weak b] _ in if let b { self?.dockMenu(app, b) } }
            add(app.rawValue, b)
        }
        for w in Prefs.webApps {
            let b = DeskButton(title: String(w[1].prefix(1)).uppercased(), name: w[1], size: 19)
            b.isOn = true
            b.action = { [weak self] in self?.launch(webApp: w) }
            b.secondary = { [weak self, weak b] _ in
                guard let self, let b else { return }
                self.showMenu([MenuItem(title: w[1], isEnabled: false), MenuItem(title: "Aus dem Dock entfernen") { [weak self] in Prefs.webApps.removeAll { $0 == w }; self?.rebuildDock() }], below: b)
            }
            add(w[0], b)
        }
        setNeedsLayout()
    }
    func launch(webApp w: [String]) {
        if let old = stack.windows.last(where: { dockKey($0) == w[0] }) { raise(old.id) } else { open(.webapp, payload: ["app": w[1], "home": w[0], "url": w[0]]) }
    }
    func browse(_ s: String) {
        guard let u = URL(string: s) else { return }
        if let id = stack.windows.last(where: { $0.app == DeskApp.browser.rawValue })?.id, let b = views[id]?.content as? BrowserContent { raise(id); b.newTab(u) } else { open(.browser, payload: ["url": s]) }
    }
    var windowTitles: [(UUID, String)] { stack.windows.compactMap { w in views[w.id].map { (w.id, $0.content.title) } } }
    func toggleLauncher() {
        if launcher != nil { closeLauncher(); return }
        guard dialog == nil else { return }
        dismissMenu(); closeOverview()
        let l = LauncherView(self)
        l.onClose = { [weak self] in self?.closeLauncher() }
        l.frame = bounds; insertSubview(l, belowSubview: overlay); launcher = l
    }
    private func closeLauncher() { launcher?.removeFromSuperview(); launcher = nil }
    func toggleOverview() {
        if overview != nil { closeOverview(); return }
        guard dialog == nil else { return }
        dismissMenu(); closeLauncher()
        let shots = stack.windows.reversed().filter(stack.isHere).compactMap { w -> (id: UUID, title: String, view: UIView)? in
            guard let v = views[w.id] else { return nil }
            let hidden = v.isHidden
            v.isHidden = false
            defer { v.isHidden = hidden }
            return v.snapshotView(afterScreenUpdates: hidden).map { (w.id, v.content.title, $0) }
        }
        guard !shots.isEmpty else { return }
        let o = OverviewView(shots)
        o.onPick = { [weak self] id in self?.closeOverview(); if let id { self?.raise(id) } }
        o.frame = bounds; insertSubview(o, belowSubview: overlay); overview = o
    }
    private func closeOverview() { overview?.removeFromSuperview(); overview = nil }

    /// Dateien haengen am Zeiger, bis die Taste losgelassen wird.
    func carry(_ urls: [URL]) {
        let l = UILabel()
        l.text = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) Objekte"; l.font = Theme.font(12, .medium); l.textColor = .white; l.textAlignment = .center
        l.backgroundColor = Theme.accent; l.layer.cornerRadius = 8; l.clipsToBounds = true
        l.frame = CGRect(x: pointer.x + 12, y: pointer.y + 8, width: min(260, l.intrinsicContentSize.width + 20), height: 24)
        insertSubview(l, belowSubview: pointerView); carried = (urls, l)
    }
    private func dropCarried() {
        guard let c = carried else { return }
        c.label.removeFromSuperview(); carried = nil
        var v = hitTest(pointer, with: nil)
        while let x = v { if let t = x as? FileDropTarget { t.drop(files: c.urls, at: convert(pointer, to: t)); return }; v = x.superview }
    }
    func screenshot() {
        let r = UIGraphicsImageRenderer(bounds: bounds), wasHidden = pointerView.isHidden
        pointerView.isHidden = true
        let d = r.pngData { _ in drawHierarchy(in: bounds, afterScreenUpdates: true) }
        pointerView.isHidden = wasHidden
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let u = FileStore.free("Bildschirmfoto \(f.string(from: Date())).png", in: FileStore.documents)
        guard (try? d.write(to: u)) != nil else { say("Bildschirmfoto nicht gesichert."); return }
        FileStore.changed(); say("Bildschirmfoto liegt in Dokumente.", action: ("Öffnen", { [weak self] in FilesContent.open(u, in: self) }))
    }

    // MARK: Menues, Dialoge, Hinweise

    func showMenu(_ items: [MenuItem], below v: UIView) { showMenu(items, at: v.convert(CGPoint(x: 0, y: v.bounds.height + 2), to: self), above: v.convert(CGPoint.zero, to: self).y) }
    func showMenu(_ items: [MenuItem], at p: CGPoint, above: CGFloat? = nil, minWidth: CGFloat = 150) {
        dismissMenu()
        guard !items.isEmpty else { return }
        let m = MenuView(items, minWidth: minWidth, maxHeight: bounds.height - 40) { [weak self] in self?.dismissMenu() }
        var f = m.frame
        f.origin.x = max(4, min(p.x, bounds.width - f.width - 4))
        if p.y + f.height > bounds.height - 6 { f.origin.y = max(6, (above ?? p.y) - f.height - 2) } else { f.origin.y = p.y }
        m.frame = f
        overlay.addSubview(m); menu = m
    }
    func dismissMenu() { menu?.removeFromSuperview(); menu = nil }
    var hasMenu: Bool { menu != nil }
    var hasDialog: Bool { dialog != nil }

    /// Wartende Dialoge, falls schon einer offen ist.
    private var waiting: [DialogView] = []
    func ask(_ title: String, _ message: String = "", field: String? = nil, secure: Bool = false, buttons: [String], done: @escaping (Int, String) -> Void) {
        let d = DialogView(title: title, message: message, field: field, secure: secure, buttons: buttons)
        d.done = { [weak self, weak d] i, s in
            d?.removeFromSuperview()
            if self?.dialog === d { self?.dialog = nil }
            if let self, let next = self.waiting.first { self.waiting.removeFirst(); self.present(next) }
            done(i, s)
        }
        if dialog == nil { present(d) } else { waiting.append(d) }
    }
    private func present(_ d: DialogView) {
        dismissMenu()
        d.frame = bounds; insertSubview(d, belowSubview: pointerView); dialog = d
    }
    func say(_ s: String, action: (String, () -> Void)? = nil) {
        toast?.removeFromSuperview()
        let v = ToastView(s, action: action)
        let size = v.intrinsicContentSize
        v.frame = CGRect(x: bounds.width - size.width - 14, y: Self.menuBar + 12, width: size.width, height: size.height)
        overlay.addSubview(v); toast = v
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 4 : 8)) { [weak self, weak v] in v?.removeFromSuperview(); if self?.toast === v { self?.toast = nil } }
    }

    // MARK: Zeiger

    private func target(at p: CGPoint) -> PointerTarget? {
        var v = hitTest(p, with: nil)
        // Der Rand eines Fensters greift ein paar Punkte weiter als das Bild
        if menu == nil, dialog == nil, launcher == nil, overview == nil, fullscreen == nil, !bar.frame.contains(p), !(dock.frame.contains(p)) {
            for w in stack.windows.reversed() where stack.isVisible(w) {
                guard let view = views[w.id] else { continue }
                if !WindowStack.edges(at: p, of: view.frame).isEmpty { return view }
                if view.frame.contains(p) { break }
            }
        }
        while let c = v { if let t = c as? PointerTarget { return t }; v = c.superview }
        return nil
    }
    private func setPointer(_ p: CGPoint) {
        pointer = CGPoint(x: min(max(0, p.x), max(0, bounds.width - 1)), y: min(max(0, p.y), max(0, bounds.height - 1)))
        pointerView.center = pointer
    }
    func movePointer(by d: CGPoint, modifiers: Modifiers) { send(PointerEvent(phase: .move, location: CGPoint(x: pointer.x + d.x, y: pointer.y + d.y), modifiers: modifiers)) }

    /// Einziger Weg fuer Zeigerereignisse, gleich ob von Maus, Trackpad oder Beruehrung.
    func send(_ event: PointerEvent) {
        var e = event
        setPointer(e.location); e.location = pointer
        if let capture {
            capture.pointer(e, at: convert(pointer, to: capture))
            if let l = carried?.label { l.frame.origin = CGPoint(x: pointer.x + 12, y: pointer.y + 8) }
            if e.phase == .up { self.capture = nil; dropCarried(); updateHover(e.modifiers) }
            return
        }
        switch e.phase {
        case .move: updateHover(e.modifiers)
        case .down:
            let t = target(at: pointer)
            if let menu, t !== menu {
                dismissMenu(); updateHover(e.modifiers)
                return // Ein Klick daneben schliesst nur das Menue
            }
            if menu == nil, dialog == nil, let v = t, let w = window(of: v), stack.front?.id != w.id { raise(w.id) }
            guard let t else {
                if e.button == .right { showMenu([MenuItem(title: "Neues Browserfenster") { [weak self] in self?.open(.browser) }, MenuItem(title: "Neuer Text") { [weak self] in self?.open(.editor) }, .separator, MenuItem(title: "Einstellungen …") { [weak self] in self?.launchSingle(.settings) }], at: pointer) }
                return
            }
            capture = t
            t.pointer(e, at: convert(pointer, to: t))
        case .up: break
        }
    }
    private func window(of v: UIView) -> WindowView? {
        var c: UIView? = v
        while let x = c { if let w = x as? WindowView { return w }; c = x.superview }
        return nil
    }
    private func updateHover(_ m: Modifiers) {
        let t = target(at: pointer)
        if t !== hovered { _ = hovered?.hover(nil, modifiers: m) }
        hovered = t
        setCursor(t?.hover(t.map { convert(pointer, to: $0) }, modifiers: m) ?? .arrow)
    }
    func setCursor(_ c: Cursor, from view: UIView? = nil) { if view == nil || view === hovered || view === capture { pointerView.cursor = c } }

    func scroll(_ d: CGPoint, modifiers: Modifiers) {
        var v: UIView? = target(at: pointer)
        while let c = v {
            if let t = c as? PointerTarget, t.wheel(d, at: convert(pointer, to: t), modifiers: modifiers) { return }
            v = c.superview
        }
    }
    /// Ohne Monitor: Zieht ein Finger hier, oder scrollt er?
    func dragsAtTouch(_ p: CGPoint) -> Bool {
        let t = target(at: p)
        return t is WindowView || t is DeskButton || t is SliderView
    }

    // MARK: Tasten

    func key(_ k: KeyStroke) {
        if let menu { menu.key(k); return }
        if let dialog { dialog.key(k); return }
        let m = k.modifiers
        if k.code == "Space", m == .control || m == .option { toggleLauncher(); return }
        if let launcher { launcher.key(k); return }
        if let overview { overview.key(k); return }
        if k.key == "F3" || (k.key == "ArrowUp" && m == .control) { toggleOverview(); return }
        if let id = stack.front?.id {
            if m == [.control, .option], k.key.hasPrefix("Arrow") {
                tile(id, k.key == "ArrowLeft" ? .left : k.key == "ArrowRight" ? .right : k.key == "ArrowUp" ? .full : nil)
                return
            }
            if m == .option, k.code == "KeyW" { requestClose(id); return }
            if m == .command, k.key == "m" { minimize(id); return }
            if m == [.control, .command], k.key.lowercased() == "f" { toggleFullscreen(id); return }
        }
        if k.key == "Tab", m.contains(.option) { if let back = stack.windows.first(where: stack.isHere) { raise(back.id) }; return }
        if m.contains(.control), m.subtracting(.shift) == .control, k.key == "ArrowLeft" || k.key == "ArrowRight" {
            showSpace(stack.space + (k.key == "ArrowLeft" ? -1 : 1), taking: m.contains(.shift) ? stack.front?.id : nil)
            return
        }
        guard let f = front else { return }
        if k.isShortcut("v", shift: true) { showClips(); return }
        if k.isShortcut("c") { f.copy(cut: false) }
        else if k.isShortcut("x") { f.copy(cut: true) }
        else if k.isShortcut("v") { f.paste() }
        else if !f.key(k), k.key == "Escape", let fullscreen { setFullscreen(fullscreen, false) }
    }
    func text(_ s: String) {
        if let menu { menu.text(s) } else if let dialog { dialog.text(s) } else if let launcher { launcher.text(s) } else if overview == nil { front?.text(s) }
    }
    /// Zuletzt Kopiertes zum Auswaehlen.
    private func showClips() {
        let clips = Desk.shared.clips
        guard !clips.isEmpty else { say("Noch nichts kopiert."); return }
        var m = clips.map { s in
            let line = s.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "Leerzeilen"
            return MenuItem(title: line.count > 50 ? line.prefix(50) + " …" : line) { [weak self] in UIPasteboard.general.string = s; self?.paste() }
        }
        m += [.separator, MenuItem(title: "Liste leeren") { Desk.shared.clearClips() }]
        showMenu(m, at: pointer)
    }
    func paste() { if dialog != nil || launcher != nil { if let s = UIPasteboard.general.string { text(s) } } else if overview == nil { front?.paste() } }

    // MARK: Sitzung

    func save() -> Data? {
        for w in stack.windows { if let c = views[w.id]?.content { stack.update(w.id) { $0.payload = c.payload } } }
        return try? JSONEncoder().encode(stack)
    }
    func restore(_ data: Data?) {
        guard let data, let old = try? JSONDecoder().decode(WindowStack.self, from: data) else { return }
        stack = old
        for w in old.windows { if let app = DeskApp(rawValue: w.app) { show(w, app) } else { stack.close(w.id) } }
    }
    func closeAll() { for (id, v) in views { v.removeFromSuperview(); v.content.closed(); stack.close(id) }; views = [:]; fullscreen = nil; arrange(); focusFront() }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

/// Liegt ueber allem, faengt aber nur Zeiger ueber eigenen Unteransichten.
private final class PassView: UIView {
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { subviews.contains { !$0.isHidden && $0.frame.contains(p) } }
}

/// Der gezeichnete Mauszeiger.
final class PointerView: UIView {
    private let arrow = CAShapeLayer(), image = UIImageView()
    var cursor: Cursor = .arrow { didSet { if cursor != oldValue { refresh() } } }
    init() {
        super.init(frame: .zero)
        let p = UIBezierPath()
        for (i, q) in [(0, 0), (0, 17.5), (4.1, 13.8), (6.9, 20.2), (9.7, 19), (6.9, 12.7), (12.4, 12.4)].enumerated() {
            i == 0 ? p.move(to: CGPoint(x: q.0, y: q.1)) : p.addLine(to: CGPoint(x: q.0, y: q.1))
        }
        p.close()
        arrow.path = p.cgPath; arrow.fillColor = UIColor.black.cgColor; arrow.strokeColor = UIColor.white.cgColor; arrow.lineWidth = 1.3; arrow.lineJoin = .round
        arrow.shadowOpacity = 0.35; arrow.shadowRadius = 1.5; arrow.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(arrow)
        image.contentMode = .center; image.tintColor = .black
        image.layer.shadowColor = UIColor.white.cgColor; image.layer.shadowOpacity = 1; image.layer.shadowRadius = 1; image.layer.shadowOffset = .zero
        addSubview(image); refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func refresh() {
        let names: [Cursor: String] = [.hand: "hand.point.up.left.fill", .text: "character.cursor.ibeam", .horizontal: "arrow.left.and.right", .vertical: "arrow.up.and.down",
                                       .diagonalDown: "arrow.up.left.and.arrow.down.right", .diagonalUp: "arrow.up.right.and.arrow.down.left", .cross: "plus", .move: "arrow.up.and.down.and.arrow.left.and.right"]
        arrow.isHidden = cursor != .arrow
        image.isHidden = cursor == .arrow || cursor == .none
        guard let n = names[cursor] else { return }
        image.image = UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold))
        image.frame = CGRect(x: -15 + (cursor == .hand ? 4 : 0), y: -15 + (cursor == .hand ? 8 : 0), width: 30, height: 30)
    }
}

/// Dialog ueber dem ganzen Desktop, optional mit einem Eingabefeld. Der letzte Knopf ist der hervorgehobene.
final class DialogView: UIView, PointerTarget {
    private let card = UIView(), title = UILabel(), message = UILabel(), field: DeskText?
    private var buttons: [DeskButton] = []
    var done: (Int, String) -> Void = { _, _ in }
    init(title t: String, message m: String, field f: String?, secure: Bool, buttons names: [String]) {
        field = f.map { _ in DeskText(singleLine: true) }
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        card.backgroundColor = Theme.window; card.layer.cornerRadius = 14; card.layer.cornerCurve = .continuous; card.shadow(24, 0.4)
        title.text = t; title.font = Theme.font(15, .semibold); title.textColor = Theme.text; title.numberOfLines = 3
        message.text = m; message.font = Theme.font(13); message.textColor = Theme.dim; message.numberOfLines = 12
        addSubview(card); card.addSubview(title); card.addSubview(message)
        if let field {
            field.isSecure = secure; field.text = f ?? ""; field.isActive = true
            field.layer.borderWidth = 1; field.layer.borderColor = UIColor(white: 0.5, alpha: 0.4).cgColor
            let stem = ((f ?? "") as NSString).deletingPathExtension as NSString
            field.select(NSRange(location: 0, length: stem.length))
            card.addSubview(field)
        }
        for (i, n) in names.enumerated() {
            let b = DeskButton(title: n) { [weak self] in self?.finish(i) }
            b.isProminent = i == names.count - 1
            buttons.append(b); card.addSubview(b)
        }
        accessibilityIdentifier = "Dialog"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w: CGFloat = min(400, bounds.width - 30), inner = w - 40
        var y: CGFloat = 20
        title.frame = CGRect(x: 20, y: y, width: inner, height: ceil(title.sizeThatFits(CGSize(width: inner, height: 200)).height)); y = title.frame.maxY + 8
        if message.text?.isEmpty == false { message.frame = CGRect(x: 20, y: y, width: inner, height: ceil(message.sizeThatFits(CGSize(width: inner, height: 400)).height)); y = message.frame.maxY + 8 }
        if let field { field.frame = CGRect(x: 20, y: y + 4, width: inner, height: 32); y = field.frame.maxY + 8 }
        y += 8
        var x = w - 16
        for b in buttons.reversed() { let bw = max(80, b.intrinsicContentSize.width + 8); x -= bw; b.frame = CGRect(x: x, y: y, width: bw, height: 32); x -= 8 }
        card.frame = CGRect(x: ((bounds.width - w) / 2).rounded(), y: ((bounds.height - y - 48) * 0.4).rounded(), width: w, height: y + 48)
    }
    private func finish(_ i: Int) { let s = field?.text ?? ""; let d = done; done = { _, _ in }; d(i, s) }
    func key(_ k: KeyStroke) {
        if k.key == "Enter" { finish(buttons.count - 1) } else if k.key == "Escape" { finish(0) }
        else if k.isShortcut("v") { if let s = UIPasteboard.general.string { text(s) } }
        else if k.isShortcut("c") { if let s = field?.copied() { UIPasteboard.general.string = s } }
        else { _ = field?.key(k) }
    }
    func text(_ s: String) { field?.insert(s) }
}

final class ToastView: UIView, PointerTarget {
    private let label = UILabel(), button: DeskButton?
    init(_ s: String, action: (String, () -> Void)?) {
        button = action.map { a in DeskButton(title: a.0) }
        super.init(frame: .zero)
        button?.action = { [weak self] in self?.removeFromSuperview(); action?.1() }
        label.text = s; label.font = Theme.font(13); label.textColor = Theme.text; label.numberOfLines = 3
        backgroundColor = Theme.window; layer.cornerRadius = 11; shadow(14, 0.3)
        addSubview(label); if let button { button.isOn = true; addSubview(button) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize {
        let s = label.sizeThatFits(CGSize(width: 300, height: 100)), b = button?.intrinsicContentSize.width ?? 0
        return CGSize(width: ceil(s.width) + 32 + (b > 0 ? b + 10 : 0), height: max(44, ceil(s.height) + 22))
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let b = button?.intrinsicContentSize.width ?? 0
        button?.frame = CGRect(x: bounds.width - b - 10, y: (bounds.height - 28) / 2, width: b, height: 28)
        label.frame = CGRect(x: 16, y: 0, width: bounds.width - 32 - (b > 0 ? b + 6 : 0), height: bounds.height)
    }
    func pointer(_ e: PointerEvent, at p: CGPoint) { if e.phase == .up, button == nil { removeFromSuperview() } }
}

/// Schieberegler in den Einstellungen.
final class SliderView: UIView, PointerTarget {
    private let track = UIView(), fill = UIView(), knob = UIView()
    private let range: ClosedRange<Double>
    private(set) var value: Double
    var onChange: ((Double, Bool) -> Void)?
    init(_ value: Double, in range: ClosedRange<Double>) {
        self.value = value; self.range = range
        super.init(frame: .zero)
        track.backgroundColor = Theme.line; fill.backgroundColor = Theme.accent; knob.backgroundColor = .white; knob.shadow(3, 0.35)
        for v in [track, fill, knob] { v.isUserInteractionEnabled = false; addSubview(v) }
        track.layer.cornerRadius = 2; fill.layer.cornerRadius = 2; knob.layer.cornerRadius = 9
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize { CGSize(width: 200, height: 28) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let x = 9 + CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)) * (bounds.width - 18), m = bounds.midY
        track.frame = CGRect(x: 0, y: m - 2, width: bounds.width, height: 4); fill.frame = CGRect(x: 0, y: m - 2, width: x, height: 4)
        knob.frame = CGRect(x: x - 9, y: m - 9, width: 18, height: 18)
    }
    func pointer(_ e: PointerEvent, at p: CGPoint) {
        let f = Double(min(1, max(0, (p.x - 9) / max(1, bounds.width - 18))))
        value = range.lowerBound + f * (range.upperBound - range.lowerBound)
        setNeedsLayout(); onChange?(value, e.phase == .up)
    }
}
