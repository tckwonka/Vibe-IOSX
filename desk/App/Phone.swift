// VibeDesk, Apache-2.0.
import UIKit
import WebKit
import GameController

/// Nimmt Beruehrungen an. Mit Monitor ist die Flaeche ein Trackpad, ohne Monitor liegt sie ueber dem Desktop.
final class TouchPad: UIView {
    var isDirect = false
    private var start = CGPoint.zero, last = CGPoint.zero, startTime: TimeInterval = 0, lastTime: TimeInterval = 0
    private var fingers = 0, moved = false, dragging = false, scrolling = false, speed = CGPoint.zero
    private var lastTap: TimeInterval = 0, hold: Timer?, ignore = false

    override init(frame: CGRect) { super.init(frame: frame); isMultipleTouchEnabled = true }
    required init?(coder: NSCoder) { fatalError() }

    private func middle(_ e: UIEvent?) -> (CGPoint, Int) {
        let t = (e?.allTouches ?? []).filter { $0.view === self && $0.phase != .ended && $0.phase != .cancelled }
        guard !t.isEmpty else { return (last, 0) }
        let s = t.reduce(CGPoint.zero) { let p = $1.location(in: self); return CGPoint(x: $0.x + p.x, y: $0.y + p.y) }
        return (CGPoint(x: s.x / CGFloat(t.count), y: s.y / CGFloat(t.count)), t.count)
    }
    private func desk(_ p: CGPoint) -> CGPoint { convert(p, to: Desk.shared.desktop) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let (p, n) = middle(event), now = CACurrentMediaTime()
        Desk.shared.stopFling()
        if fingers == 0 {
            ignore = MouseInput.isRecent && Desk.shared.hasMonitor
            start = p; startTime = now; moved = false; scrolling = false; speed = .zero
            Desk.shared.phone?.takeKeyboard()
            if isDirect { Desk.shared.movePointer(to: desk(p)) }
            hold?.invalidate()
            if !ignore {
                hold = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                    guard let self, !self.moved, self.fingers == 1 else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if self.isDirect { self.moved = true; Desk.shared.click(.right) } else { self.dragging = true; Desk.shared.press(.left) }
                }
                // Tippen und gleich wieder aufsetzen zieht
                if !isDirect, now - lastTap < 0.28 { dragging = true; Desk.shared.press(.left) }
            }
        } else if n > 1 { hold?.invalidate() }
        fingers = max(fingers, n); last = p; lastTime = now
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !ignore else { return }
        let (p, n) = middle(event), now = CACurrentMediaTime(), d = CGPoint(x: p.x - last.x, y: p.y - last.y), t = max(now - lastTime, 1 / 240)
        if n != fingers, fingers > 1 { last = p; return } // ein Finger ist schon weg, der Schwerpunkt springt
        if !moved, hypot(p.x - start.x, p.y - start.y) < (fingers > 1 ? 4 : isDirect ? 8 : 3) { return }
        if !moved {
            moved = true; hold?.invalidate()
            if fingers > 1 { scrolling = true }
            else if isDirect, !dragging {
                if Desk.shared.desktop.dragsAtTouch(desk(start)) { dragging = true; Desk.shared.press(.left) } else { scrolling = true }
            }
        }
        if scrolling {
            let k = isDirect ? 1 / max(0.1, Desk.shared.desktop.transform.a) : 1.6, s = CGPoint(x: -d.x * k, y: -d.y * k)
            speed = CGPoint(x: speed.x * 0.6 + s.x / CGFloat(t) * 0.4, y: speed.y * 0.6 + s.y / CGFloat(t) * 0.4)
            Desk.shared.scroll(s)
        } else if isDirect { if dragging { Desk.shared.movePointer(to: desk(p)) } }
        else if fingers == 1 { Desk.shared.movePointer(by: Acceleration.apply(d, interval: t, speed: Prefs.speed)) }
        last = p; lastTime = now
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard middle(event).1 == 0 else { return }
        finish(tap: !moved && CACurrentMediaTime() - startTime < 0.4)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if middle(event).1 == 0 { finish(tap: false) } }
    private func finish(tap: Bool) {
        hold?.invalidate()
        let now = CACurrentMediaTime()
        if ignore || (tap && MouseInput.isRecent && Desk.shared.hasMonitor) {}
        else if dragging { Desk.shared.release(.left); if tap { lastTap = now } }
        else if tap { Desk.shared.click(fingers == 2 ? .right : fingers == 3 ? .middle : .left); lastTap = fingers == 1 ? now : 0 }
        else if scrolling, now - lastTime < 0.05 { Desk.shared.fling(speed) }
        fingers = 0; dragging = false; scrolling = false; ignore = false
    }
}

/// Alles, was auf dem iPhone selbst zu sehen ist.
final class PhoneController: UIViewController {
    let desktopHost = UIView()
    private let pad = TouchPad(), sink = KeySink(), bar = UIStackView(), keys = UIStackView(), info = UILabel(), dots = UIImageView()
    private var keyboardButton: UIButton!, page: UIView?
    private var barBottom: NSLayoutConstraint!
    private var registration: Any?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [.bottom, .top] }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(rgb: 0x101214); overrideUserInterfaceStyle = .dark
        desktopHost.clipsToBounds = true
        info.numberOfLines = 0; info.textAlignment = .center; info.font = Theme.font(15); info.textColor = UIColor(white: 1, alpha: 0.55)
        info.isUserInteractionEnabled = false
        keyboardButton = button("keyboard", "Tastatur") { [weak self] in self?.toggleKeyboard() }
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        for v in [keyboardButton!, pasteHost, button("iphone.and.arrow.forward", "Dateien in den Desktop holen") { Desk.shared.importFiles(to: FileStore.downloads) },
                  button("photo.on.rectangle", "Fotos in den Desktop holen") { Desk.shared.importPhotos(to: FileStore.downloads) },
                  button("hand.tap", "Webseite hier bedienen") { if let b = Desk.shared.desktop.front as? BrowserContent, let s = b.surface { Desk.shared.lendToPhone(s) } else { Desk.shared.desktop.say("Öffne zuerst eine Webseite.") } }] { bar.addArrangedSubview(v) }
        func k(_ t: String, _ s: KeyStroke) -> UIButton { button(nil, t) { Desk.shared.desktop.key(s) } }
        for v in [k("esc", KeyStroke(key: "Escape")), k("tab", KeyStroke(key: "Tab")), k("⌘C", KeyStroke(key: "c", modifiers: .command)), k("⌘Z", KeyStroke(key: "z", modifiers: .command)), k("⌘S", KeyStroke(key: "s", modifiers: .command)),
                  k("←", KeyStroke(key: "ArrowLeft")), k("↑", KeyStroke(key: "ArrowUp")), k("↓", KeyStroke(key: "ArrowDown")), k("→", KeyStroke(key: "ArrowRight"))] { keys.addArrangedSubview(v) }
        for s in [bar, keys] { s.distribution = .fillEqually; s.spacing = 6 }
        keys.isHidden = true
        let foot = UIStackView(arrangedSubviews: [keys, bar]); foot.axis = .vertical; foot.spacing = 6
        for v in [desktopHost, info, pad, foot, sink] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let g = view.safeAreaLayoutGuide
        barBottom = foot.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -4)
        NSLayoutConstraint.activate([
            foot.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 10), foot.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -10), barBottom,
            bar.heightAnchor.constraint(equalToConstant: 36), keys.heightAnchor.constraint(equalToConstant: 34),
            desktopHost.topAnchor.constraint(equalTo: g.topAnchor), desktopHost.leadingAnchor.constraint(equalTo: g.leadingAnchor), desktopHost.trailingAnchor.constraint(equalTo: g.trailingAnchor), desktopHost.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -6),
            pad.topAnchor.constraint(equalTo: desktopHost.topAnchor), pad.leadingAnchor.constraint(equalTo: desktopHost.leadingAnchor), pad.trailingAnchor.constraint(equalTo: desktopHost.trailingAnchor), pad.bottomAnchor.constraint(equalTo: desktopHost.bottomAnchor),
            info.centerXAnchor.constraint(equalTo: pad.centerXAnchor), info.centerYAnchor.constraint(equalTo: pad.centerYAnchor), info.widthAnchor.constraint(equalTo: pad.widthAnchor, constant: -60),
            sink.topAnchor.constraint(equalTo: view.topAnchor), sink.leadingAnchor.constraint(equalTo: view.leadingAnchor), sink.widthAnchor.constraint(equalToConstant: 1), sink.heightAnchor.constraint(equalToConstant: 1),
        ])
        view.keyboardLayoutGuide.usesBottomSafeArea = true
        sink.onKey = { Desk.shared.desktop.key($0) }
        sink.onText = { Desk.shared.desktop.text($0) }
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated); takeKeyboard()
        // Erst jetzt gehoert die Ansicht zu einer Szene. Frueher angemeldet bleibt ein schon angesteckter Monitor unbemerkt
        if !isMonitorRegistered { isMonitorRegistered = true; registerMonitor(); DispatchQueue.main.async { [weak self] in self?.addPasteControl() } }
    }
    private let pasteHost = UIView()
    /// Apples Einfuegen-Knopf fragt beim Aufbau einen Systemdienst und haelt so lange alles an. Darum kommt er erst nach dem ersten Bild.
    private func addPasteControl() {
        let c = UIPasteControl.Configuration()
        c.displayMode = .iconOnly; c.cornerStyle = .capsule; c.baseBackgroundColor = UIColor(rgb: 0x2C2E30); c.baseForegroundColor = .white
        let p = UIPasteControl(configuration: c)
        p.target = self; p.accessibilityIdentifier = "Einfügen"
        p.frame = pasteHost.bounds; p.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pasteHost.addSubview(p)
    }
    private var isMonitorRegistered = false

    /// Ab iOS 27 bekommt eine App den Monitor nur, wenn sie ihn hier anmeldet. Aeltere Systeme nehmen den Eintrag in der Info.plist.
    private func registerMonitor() {
        #if SDK27
        if #available(iOS 27.0, *) {
            let c = UISceneConfiguration(name: "Monitor", sessionRole: .windowExternalDisplayNonInteractive)
            c.delegateClass = MonitorSceneDelegate.self
            registration = registerSceneAccessory(UISceneAccessory.externalNonInteractive(sceneConfiguration: c))
        }
        #endif
    }
    /// Ein Monitor ist da, iOS hat uns aber keine Szene dafuer gegeben: noch einmal anmelden.
    func renewMonitorIfMissed() {
        #if SDK27
        guard #available(iOS 27.0, *), let r = registration as? UISceneAccessoryRegistration, !Desk.shared.hasMonitor, r.isAvailable || UIScreen.screens.count > 1 else { return }
        unregisterSceneAccessory(r); registerMonitor()
        #endif
    }
    /// Fuer den Selbsttest
    var monitorState: String {
        #if SDK27
        if #available(iOS 27.0, *), let r = registration as? UISceneAccessoryRegistration { return r.isAvailable ? "verfuegbar" : "nicht verfuegbar" }
        #endif
        return "ohne Anmeldung"
    }

    private func button(_ symbol: String?, _ name: String, _ f: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.filled()
        c.baseBackgroundColor = UIColor(white: 1, alpha: 0.12); c.baseForegroundColor = .white; c.contentInsets = .zero
        if let symbol { c.image = UIImage(systemName: symbol) } else { c.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: Theme.font(14, .medium)])) }
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in f() })
        b.accessibilityLabel = name; b.accessibilityIdentifier = name
        return b
    }

    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); if !Desk.shared.hasMonitor { Desk.shared.layoutHost() } }

    func modeChanged() {
        guard isViewLoaded else { return }
        let m = Desk.shared.hasMonitor
        pad.isDirect = !m; desktopHost.isHidden = m; info.isHidden = !m
        info.text = "Trackpad\n\n" + (GCMouse.current == nil ? "Tippen klickt, zwei Finger tippen für Rechtsklick, zwei Finger ziehen scrollt. Gedrückt halten oder doppelt tippen und ziehen verschiebt." : "Maus verbunden.")
    }

    // MARK: Tastatur

    func takeKeyboard() { if page == nil, presentedViewController == nil, !sink.isFirstResponder { sink.becomeFirstResponder() } }
    private func toggleKeyboard() {
        sink.showsKeyboard.toggle(); keys.isHidden = !sink.showsKeyboard
        takeKeyboard()
        keyboardButton.configuration?.image = UIImage(systemName: sink.showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
    }
    override func paste(itemProviders p: [NSItemProvider]) {
        for x in p where x.canLoadObject(ofClass: NSString.self) {
            _ = x.loadObject(ofClass: NSString.self) { s, _ in if let s = s as? String { DispatchQueue.main.async { Desk.shared.desktop.text(s) } } }
        }
    }
    override func canPaste(_ p: [NSItemProvider]) -> Bool { p.contains { $0.canLoadObject(ofClass: NSString.self) } }

    // MARK: Fenster des iPhones

    func show(_ c: UIViewController) {
        sink.resignFirstResponder()
        if let a = c as? UIActivityViewController { a.completionWithItemsHandler = { [weak self] _, _, _, _ in DispatchQueue.main.async { self?.takeKeyboard() } } }
        if presentedViewController != nil { dismiss(animated: false) { [weak self] in self?.present(c, animated: true) } } else { present(c, animated: true) }
    }
    /// Zeigt eine Webseite zum direkten Beruehren, etwa fuer Passwoerter, Passkeys und Datumsfelder.
    func showPage(_ w: WKWebView) {
        sink.resignFirstResponder()
        let box = UIView(); box.backgroundColor = .black
        let done = button(nil, "Zurück zum Desktop") { Desk.shared.endLending() }
        for v in [w, done] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(v) }
        box.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(box)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: view.topAnchor), box.bottomAnchor.constraint(equalTo: view.bottomAnchor), box.leadingAnchor.constraint(equalTo: view.leadingAnchor), box.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            done.topAnchor.constraint(equalTo: g.topAnchor, constant: 4), done.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 10), done.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -10), done.heightAnchor.constraint(equalToConstant: 38),
            w.topAnchor.constraint(equalTo: done.bottomAnchor, constant: 6), w.leadingAnchor.constraint(equalTo: g.leadingAnchor), w.trailingAnchor.constraint(equalTo: g.trailingAnchor), w.bottomAnchor.constraint(equalTo: g.bottomAnchor),
        ])
        page = box
    }
    func hidePage() {
        // Die Seite geht zurueck in ihr Fenster und wird dort wieder ueber `frame` angeordnet
        page?.subviews.compactMap { $0 as? WKWebView }.forEach { $0.removeFromSuperview(); $0.translatesAutoresizingMaskIntoConstraints = true }
        page?.removeFromSuperview(); page = nil
        takeKeyboard()
    }
}
