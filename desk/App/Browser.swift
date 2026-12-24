// VibeDesk, Apache-2.0.
import UIKit
import WebKit

final class BrowserContent: DeskContent {
    final class Tab { let surface: WebSurface; var observers: [NSKeyValueObservation] = []; var pending: URL?; init(_ s: WebSurface) { surface = s }
        /// Zuletzt wirklich gezeigte Seite. Ein angefangener Download zaehlt nicht.
        var address: URL? { pending ?? surface.webView.backForwardList.currentItem?.url ?? surface.webView.url }
    }
    private(set) var tabs: [Tab] = []
    private var current = 0
    private let tabBar = UIView(), tools = UIView(), address = DeskText(singleLine: true, font: Theme.font(13), hint: "Suchen oder Adresse eingeben"), progress = UIView(), start = StartPage(), hints = DeskList(rowHeight: 32)
    private var hintURLs: [URL] = []
    private var back: DeskButton!, forward: DeskButton!, reload: DeskButton!, star: DeskButton!, more: DeskButton!, plus: DeskButton!
    private var chips: [(DeskButton, DeskButton)] = []
    private var isAddressFocused = false, isEditing = false
    private var lastType: [ObjectIdentifier: String] = [:]
    private static var recentlyClosed: [URL] = []
    /// Als App im Dock: ohne Tabs und Adresszeile.
    private let isApp: Bool, appName: String, appURL: String
    override var titleAccessory: UIView? { isApp ? nil : tabBar }

    init(_ p: [String: String]) {
        isApp = p["app"] != nil; appName = p["app"] ?? ""; appURL = p["home"] ?? ""
        super.init(frame: .zero)
        back = DeskButton(symbol: "chevron.left", name: "Zurück") { [weak self] in self?.web?.goBack() }
        forward = DeskButton(symbol: "chevron.right", name: "Vor") { [weak self] in self?.web?.goForward() }
        reload = DeskButton(symbol: "arrow.clockwise", name: "Neu laden") { [weak self] in guard let w = self?.web else { return }; w.isLoading ? w.stopLoading() : self?.reloadPage() }
        star = DeskButton(symbol: "star", name: "Lesezeichen") { [weak self] in self?.toggleBookmark() }
        more = DeskButton(symbol: "iphone", name: "Auf dem iPhone bedienen") { [weak self] in if let s = self?.surface { Desk.shared.lendToPhone(s) } }
        plus = DeskButton(symbol: "plus", name: "Neuer Tab", size: 12) { [weak self] in self?.newTab(nil) }
        tools.backgroundColor = Theme.bar; progress.backgroundColor = Theme.accent
        address.view.accessibilityIdentifier = "Adresse"
        for v in [back!, forward!, reload!, address, star!, more!, progress] { tools.addSubview(v) }
        tabBar.addSubview(plus)
        addSubview(tools); addSubview(start); addSubview(hints)
        hints.backgroundColor = Theme.window; hints.layer.cornerRadius = 8; hints.layer.borderWidth = 1; hints.layer.borderColor = UIColor(white: 0.5, alpha: 0.35).cgColor
        hints.isHidden = true; hints.opensOnClick = true; hints.accessibilityIdentifier = "Vorschläge"
        hints.onOpen = { [weak self] i in if let u = self?.hintURLs[safe: i] { self?.load(u) } }
        address.onChange = { [weak self] in self?.updateHints() }
        address.onFocusRequest = { [weak self] in self?.focusAddress(true, select: false) }
        address.onSubmit = { [weak self] in self?.submit() }
        start.onOpen = { [weak self] in self?.load($0) }
        let urls = (p["urls"] ?? "").split(separator: "\n").compactMap { URL(string: String($0)) }
        for u in urls { newTab(u, background: true, lazy: true) }
        if tabs.isEmpty { newTab(p["url"].flatMap(URL.init(string:))) } else { select(min(Int(p["tab"] ?? "") ?? 0, tabs.count - 1)) }
    }
    required init?(coder: NSCoder) { fatalError() }

    var surface: WebSurface? { tabs[safe: current]?.surface }
    private var web: WKWebView? { surface?.webView }
    override var payload: [String: String] {
        let urls = tabs.compactMap(\.address).filter { $0.scheme?.hasPrefix("http") == true }
        let mine = tabs[safe: current]?.address
        return (isApp ? ["app": appName, "home": appURL] : [:]).merging(["urls": urls.map(\.absoluteString).joined(separator: "\n"), "tab": String(urls.firstIndex { $0 == mine } ?? 0)]) { $1 }
    }

    // MARK: Tabs

    @discardableResult
    func newTab(_ u: URL?, background: Bool = false, lazy: Bool = false, configuration: WKWebViewConfiguration? = nil) -> Tab {
        let s = WebSurface(configuration: configuration ?? WebHub.shared.configuration), t = Tab(s)
        WebHub.shared.add(s)
        s.desktop = desktop
        s.webView.navigationDelegate = self; s.webView.uiDelegate = self
        s.onOpen = { [weak self] u, bg in guard let self else { return }; if self.isApp { self.desktop?.browse(u.absoluteString) } else { self.newTab(u, background: bg) } }
        s.onFocusRequest = { [weak self] in self?.focusAddress(false) }
        s.onEditable = { [weak self] in self?.isEditing = $0 }
        s.isHidden = true
        insertSubview(s, at: 0)
        let w = s.webView
        t.observers = [w.observe(\.title) { [weak self] _, _ in self?.refresh() }, w.observe(\.url) { [weak self] _, _ in self?.refresh() }, w.observe(\.canGoBack) { [weak self] _, _ in self?.refresh() },
                       w.observe(\.canGoForward) { [weak self] _, _ in self?.refresh() }, w.observe(\.isLoading) { [weak self] _, _ in self?.refresh() }, w.observe(\.estimatedProgress) { [weak self] _, _ in self?.layoutProgress() }]
        let at = tabs.isEmpty ? 0 : lazy ? tabs.count : current + 1
        tabs.insert(t, at: at)
        // Wiederhergestellte Tabs laden erst, wenn man sie ansieht. Das spart Speicher und Akku.
        if let u { if lazy { t.pending = u } else { w.load(URLRequest(url: u)) } }
        if background { refresh() } else { select(at); if u == nil, configuration == nil { focusAddress(true) } }
        return t
    }
    private func select(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        surface?.isActive = false
        current = i
        if let u = tabs[i].pending { tabs[i].pending = nil; tabs[i].surface.webView.load(URLRequest(url: u)) }
        for (j, t) in tabs.enumerated() { t.surface.isHidden = j != i }
        focusAddress(false)
        refresh(); setNeedsLayout()
    }
    private func closeTab(_ i: Int) {
        guard tabs.count > 1 else { desktop?.requestClose(windowID); return }
        let t = tabs.remove(at: i)
        if let u = t.pending ?? t.surface.webView.url { Self.recentlyClosed.append(u) }
        discard(t)
        select(i < current || current >= tabs.count ? max(0, current - 1) : current)
    }
    private func discard(_ t: Tab) { t.observers = []; if t.surface.isLent { Desk.shared.endLending() }; t.surface.webView.stopLoading(); t.surface.webView.loadHTMLString("", baseURL: nil); t.surface.removeFromSuperview() }
    override func closed() { tabs.forEach(discard); tabs = [] }

    private var isStart: Bool { guard let t = tabs[safe: current] else { return true }; return t.pending == nil && t.surface.webView.url == nil && !t.surface.webView.isLoading }

    private func refresh() {
        guard let w = web else { return }
        title = isApp ? appName : w.title?.isEmpty == false ? w.title! : isStart ? "Neuer Tab" : Address.display(w.url)
        back.isEnabled = w.canGoBack; forward.isEnabled = w.canGoForward
        reload.setSymbol(w.isLoading ? "xmark" : "arrow.clockwise")
        star.setSymbol(Prefs.bookmarks.contains { $0.first == w.url?.absoluteString } ? "star.fill" : "star")
        if !isAddressFocused { address.text = Address.display(w.url) }
        start.isHidden = !isStart; surface?.isHidden = isStart
        while chips.count > tabs.count { let c = chips.removeLast(); c.0.removeFromSuperview(); c.1.removeFromSuperview() }
        while chips.count < tabs.count {
            let i = chips.count
            let a = DeskButton(title: "", size: 12) { [weak self] in self?.select(i) }, x = DeskButton(symbol: "xmark", name: "Tab schließen", size: 8) { [weak self] in self?.closeTab(i) }
            tabBar.addSubview(a); tabBar.addSubview(x); chips.append((a, x))
        }
        for (i, t) in tabs.enumerated() {
            let v = t.surface.webView
            chips[i].0.title = v.title?.isEmpty == false ? v.title : t.pending?.host ?? v.url?.host ?? "Neuer Tab"
            chips[i].0.isOn = i == current
        }
        layoutTabs(); layoutProgress()
    }
    private func layoutTabs() {
        let w = min(200, max(40, (tabBar.bounds.width - 34) / CGFloat(max(1, tabs.count))))
        for (i, c) in chips.enumerated() {
            c.0.frame = CGRect(x: CGFloat(i) * w, y: 0, width: w - 3, height: 28)
            c.1.frame = CGRect(x: CGFloat(i) * w + w - 25, y: 4, width: 20, height: 20)
            c.1.isHidden = w < 70; c.0.trailing = w < 70 ? 0 : 22
        }
        plus.frame = CGRect(x: CGFloat(tabs.count) * w + 2, y: 0, width: 28, height: 28)
    }
    private func layoutProgress() {
        let w = web
        progress.isHidden = w?.isLoading != true
        progress.frame = CGRect(x: 0, y: 36, width: bounds.width * CGFloat(w?.estimatedProgress ?? 0), height: 2)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        for t in tabs { t.surface.desktop = desktop }
        let isFull = superview?.superview.flatMap { $0 as? WindowView }?.isFullscreen ?? false, h: CGFloat = isFull || isApp ? 0 : 38
        tools.isHidden = isFull || isApp
        tools.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        back.frame = CGRect(x: 8, y: 5, width: 28, height: 28); forward.frame = CGRect(x: 38, y: 5, width: 28, height: 28); reload.frame = CGRect(x: 68, y: 5, width: 28, height: 28)
        more.frame = CGRect(x: bounds.width - 36, y: 5, width: 28, height: 28); star.frame = CGRect(x: bounds.width - 66, y: 5, width: 28, height: 28)
        address.frame = CGRect(x: 102, y: 5, width: max(60, bounds.width - 176), height: 28)
        let page = CGRect(x: 0, y: h, width: bounds.width, height: bounds.height - h)
        for t in tabs { t.surface.frame = page }
        start.frame = page
        hints.frame = CGRect(x: address.frame.minX, y: h, width: address.bounds.width, height: CGFloat(hintURLs.count) * 32)
        layoutTabs(); layoutProgress()
    }

    // MARK: Adresse

    /// Lesezeichen und besuchte Seiten, die zum Getippten passen.
    private func updateHints() {
        let q = address.text.trimmingCharacters(in: .whitespaces)
        var seen = Set<String>(), found: [(score: Int, page: [String])] = []
        if isAddressFocused, !q.isEmpty, q != web?.url?.absoluteString {
            for (bonus, pages) in [(5, Prefs.bookmarks), (0, Prefs.history)] {
                for p in pages where p.count == 2 && seen.insert(p[0]).inserted {
                    let shown = Address.display(URL(string: p[0]))
                    if let s = [Match.score(q, p[1]), Match.score(q, shown)].compactMap({ $0 }).max() { found.append((s + bonus, p)) }
                }
            }
        }
        // Bei gleicher Wertung bleibt die Reihenfolge, also das zuletzt Besuchte vorn
        let top = found.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.prefix(6).map(\.element.page)
        hintURLs = top.compactMap { URL(string: $0[0]) }
        hints.rows = top.map { DeskList.Row(symbol: "clock", title: $0[1].isEmpty ? $0[0] : $0[1], trailing: Address.display(URL(string: $0[0]))) }
        hints.pick([], notify: false); hints.isHidden = hintURLs.isEmpty
        setNeedsLayout()
    }
    private func hideHints() { hintURLs = []; hints.isHidden = true }
    private func focusAddress(_ on: Bool, select: Bool = true) {
        if !on { hideHints() }
        let was = isAddressFocused
        isAddressFocused = on
        let front = desktop?.front === self || desktop == nil
        address.isActive = on && front; surface?.isActive = !on && front
        if on, !was { address.text = web?.url.map { $0.isFileURL ? $0.lastPathComponent : $0.absoluteString } ?? "" }
        if on, select || !was { address.selectAll() }
        if !on { address.text = Address.display(web?.url) }
    }
    override func focusChanged(_ f: Bool) { address.isActive = f && isAddressFocused; surface?.isActive = f && !isAddressFocused }
    private func submit() { if let u = Address.url(from: address.text, engine: Prefs.engine) { load(u) } }
    func load(_ u: URL) { web?.load(URLRequest(url: u)); focusAddress(false); refresh() }
    private func reloadPage() { if web?.url != nil { web?.reload() } }
    private func toggleBookmark() {
        guard let u = web?.url, u.scheme?.hasPrefix("http") == true else { return }
        if let i = Prefs.bookmarks.firstIndex(where: { $0.first == u.absoluteString }) { Prefs.bookmarks.remove(at: i) } else { Prefs.bookmarks.append([u.absoluteString, web?.title ?? Address.display(u)]) }
        start.reload(); refresh()
    }
    static func clearData(_ done: @escaping () -> Void) { Prefs.history = []; WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast, completionHandler: done) }

    override var menus: [(title: String, items: [MenuItem])] {
        let marks = Prefs.bookmarks.prefix(30).map { b in MenuItem(title: String((b.last ?? "").prefix(60))) { [weak self] in b.first.flatMap(URL.init(string:)).map { self?.load($0) } } }
        var past = Prefs.history.prefix(15).map { h in MenuItem(title: String((h[1].isEmpty ? h[0] : h[1]).prefix(60))) { [weak self] in URL(string: h[0]).map { self?.load($0) } } }
        past += [.separator, MenuItem(title: "Verlauf löschen", isEnabled: !past.isEmpty) { Prefs.history = [] }]
        return [("Tab", [MenuItem(title: "Neuer Tab", shortcut: "⌘T") { [weak self] in self?.newTab(nil) }, MenuItem(title: "Tab schließen", shortcut: "⌘W") { [weak self] in if let self { self.closeTab(self.current) } },
                         MenuItem(title: "Geschlossenen Tab öffnen", shortcut: "⇧⌘T", isEnabled: !Self.recentlyClosed.isEmpty) { [weak self] in self?.reopen() }, .separator,
                         MenuItem(title: "Als App ins Dock", isEnabled: !isApp && web?.url != nil) { [weak self] in self?.addToDock() },
                         MenuItem(title: "Auf dem iPhone bedienen") { [weak self] in if let s = self?.surface { Desk.shared.lendToPhone(s) } }, MenuItem(title: "An iPhone-App senden …", isEnabled: web?.url != nil) { [weak self] in if let u = self?.web?.url { Desk.shared.share([u]) } }]),
                ("Ansicht", [MenuItem(title: "Größer", shortcut: "⌘+") { [weak self] in self?.zoom(1.1) }, MenuItem(title: "Kleiner", shortcut: "⌘-") { [weak self] in self?.zoom(1 / 1.1) }, MenuItem(title: "Originalgröße", shortcut: "⌘0") { [weak self] in self?.zoom(nil) }]),
                ("Verlauf", past),
                ("Lesezeichen", marks.isEmpty ? [MenuItem(title: "Noch keine. Der Stern legt eins an.", isEnabled: false)] : Array(marks))]
    }
    private func addToDock() {
        guard let u = web?.url else { return }
        desktop?.ask("Als App ins Dock", "Die Seite öffnet dann in einem eigenen Fenster ohne Adresszeile.", field: String((web?.title ?? u.host ?? "").prefix(30)), buttons: ["Abbrechen", "Hinzufügen"]) { [weak self] i, n in
            guard i == 1 else { return }
            Prefs.webApps.removeAll { $0[0] == u.absoluteString }
            Prefs.webApps.append([u.absoluteString, n.isEmpty ? u.host ?? "Web-App" : n]); self?.desktop?.rebuildDock()
        }
    }
    private func reopen() { if let u = Self.recentlyClosed.popLast() { newTab(u) } }
    private func zoom(_ f: CGFloat?) { guard let w = web else { return }; w.pageZoom = f.map { min(3, max(0.5, w.pageZoom * $0)) } ?? 1 }

    // MARK: Tasten

    override func key(_ k: KeyStroke) -> Bool {
        if k.isShortcut("l") { focusAddress(true); return true }
        if k.isShortcut("t") { newTab(nil); return true }
        if k.isShortcut("t", shift: true) { reopen(); return true }
        if k.isShortcut("w") { closeTab(current); return true }
        if k.isShortcut("n") { desktop?.open(.browser); return true }
        if k.isShortcut("r") { reloadPage(); return true }
        if k.isShortcut("d") { toggleBookmark(); return true }
        if k.isShortcut("f") { find(); return true }
        if k.isCommand, k.key == "[" || (k.key == "ArrowLeft" && k.modifiers == .command && !isAddressFocused && !isEditing) { web?.goBack(); return true }
        if k.isCommand, k.key == "]" || (k.key == "ArrowRight" && k.modifiers == .command && !isAddressFocused && !isEditing) { web?.goForward(); return true }
        if k.isCommand, k.key == "+" || k.key == "=" { zoom(1.1); return true }
        if k.isCommand, k.key == "-" { zoom(1 / 1.1); return true }
        if k.isCommand, k.key == "0" { zoom(nil); return true }
        if k.isCommand, let n = Int(k.key), n > 0 { select(n == 9 ? tabs.count - 1 : n - 1); return true }
        if k.key == "Tab", k.modifiers.contains(.control) { select((current + (k.modifiers.contains(.shift) ? tabs.count - 1 : 1)) % tabs.count); return true }
        if isAddressFocused {
            if !hints.isHidden {
                if k.key == "Escape" { hideHints(); return true }
                if k.key == "ArrowDown" || k.key == "ArrowUp" { return hints.key(k) }
                if k.key == "Enter", let i = hints.picked.first, let u = hintURLs[safe: i] { load(u); return true }
            }
            if k.key == "Escape" { focusAddress(false); return true }
            return address.key(k)
        }
        surface?.key(k)
        return k.key != "Escape"
    }
    override func text(_ s: String) { if isAddressFocused { address.insert(s) } else { surface?.text(s, code: Desk.shared.lastCode(for: s)) } }
    override func copy(cut: Bool) { if isAddressFocused { if let s = cut ? address.cut() : address.copied() { UIPasteboard.general.string = s } } else { surface?.copy(cut: cut) } }
    override func paste() { if isAddressFocused { if let s = UIPasteboard.general.string { address.insert(s) } } else { surface?.paste() } }
    private var lastSearch = ""
    private func find() {
        desktop?.ask("Auf der Seite suchen", field: lastSearch, buttons: ["Abbrechen", "Weitersuchen"]) { [weak self] i, s in
            guard i == 1, !s.isEmpty, let self else { return }
            self.lastSearch = s
            self.web?.find(s, configuration: WKFindConfiguration()) { r in if !r.matchFound { self.desktop?.say("„\(s)“ kommt auf der Seite nicht vor.") } }
        }
    }
}

extension BrowserContent: WKNavigationDelegate, WKUIDelegate {
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { WebHub.shared.surface(w)?.pageChanged(); w.pageZoom = w.pageZoom }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { failed(w, e) }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { failed(w, e) }
    private func failed(_ w: WKWebView, _ e: Error) {
        let x = e as NSError
        // Abgebrochen (-999) oder als Download uebernommen (102) ist kein Fehler
        guard x.code != NSURLErrorCancelled, !(x.domain == "WebKitErrorDomain" && x.code == 102) else { refresh(); return }
        desktop?.say(x.code == NSURLErrorNotConnectedToInternet ? "Keine Internetverbindung." : "Die Seite lädt nicht: \(e.localizedDescription)")
        refresh()
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { WebHub.shared.surface(w)?.pageChanged(); w.reload() }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.shouldPerformDownload { decisionHandler(.download); return }
        if let u = a.request.url, let s = u.scheme?.lowercased(), !["http", "https", "about", "blob", "data", "file"].contains(s) {
            decisionHandler(.cancel)
            // mailto, tel und App-Links gehoeren aufs iPhone, aber nur nach Rueckfrage
            desktop?.ask("Auf dem iPhone öffnen?", String(u.absoluteString.prefix(120)), buttons: ["Abbrechen", "Öffnen"]) { i, _ in if i == 1 { UIApplication.shared.open(u) } }
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let http = r.response as? HTTPURLResponse
        if r.isForMainFrame, http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true || !r.canShowMIMEType { decisionHandler(.download); return }
        if r.isForMainFrame { lastType[ObjectIdentifier(w)] = r.response.mimeType }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        if let u = w.url, u.scheme?.hasPrefix("http") == true { Prefs.history = [[u.absoluteString, w.title ?? ""]] + Prefs.history.filter { $0[0] != u.absoluteString } }
        WebHub.shared.surface(w)?.isNativeDocument = lastType[ObjectIdentifier(w)] == "application/pdf"
        // Seiten mit fester Breite zieht iOS auf Fensterbreite gross. Am PC blieben sie klein und bekaemen den Platz.
        if w.scrollView.zoomScale > 1.02 { w.evaluateJavaScript("document.querySelectorAll('meta[name=viewport]').forEach((m) => { m.content = 'width=device-width, initial-scale=1'; })") }
    }
    func webView(_ w: WKWebView, navigationAction a: WKNavigationAction, didBecome d: WKDownload) { d.delegate = Downloads.shared }
    func webView(_ w: WKWebView, navigationResponse r: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = Downloads.shared }

    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        newTab(nil, configuration: c).surface.webView
    }
    func webViewDidClose(_ w: WKWebView) { if let i = tabs.firstIndex(where: { $0.surface.webView === w }), tabs.count > 1 { closeTab(i) } }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let desktop else { completionHandler(); return }
        desktop.ask(f.securityOrigin.host, m, buttons: ["OK"]) { _, _ in completionHandler() }
    }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard let desktop else { completionHandler(false); return }
        desktop.ask(f.securityOrigin.host, m, buttons: ["Abbrechen", "OK"]) { i, _ in completionHandler(i == 1) }
    }
    func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt m: String, defaultText t: String?, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        guard let desktop else { completionHandler(nil); return }
        desktop.ask(f.securityOrigin.host, m, field: t ?? "", buttons: ["Abbrechen", "OK"]) { i, s in completionHandler(i == 1 ? s : nil) }
    }
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard let desktop else { decisionHandler(.deny); return }
        let what = type == .camera ? "die Kamera" : type == .microphone ? "das Mikrofon" : "Kamera und Mikrofon"
        desktop.ask("\(o.host) möchte \(what) benutzen", buttons: ["Ablehnen", "Erlauben"]) { i, _ in decisionHandler(i == 1 ? .grant : .deny) }
    }
}

final class Downloads: NSObject, WKDownloadDelegate {
    static let shared = Downloads()
    /// Letzter Schritt, fuer den Selbsttest
    private(set) var state = "nie begonnen"
    private var running: [ObjectIdentifier: (WKDownload, URL)] = [:]
    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename n: String, completionHandler: @escaping (URL?) -> Void) {
        let u = FileStore.free(n, in: FileStore.downloads)
        running[ObjectIdentifier(d)] = (d, u)
        Desk.shared.desktop.say("„\(u.lastPathComponent)“ wird geladen …")
        state = "laedt nach \(u.lastPathComponent)"
        completionHandler(u)
    }
    func downloadDidFinish(_ d: WKDownload) {
        state = "fertig"
        guard let (_, u) = running.removeValue(forKey: ObjectIdentifier(d)) else { return }
        FileStore.changed()
        Desk.shared.desktop.say("„\(u.lastPathComponent)“ ist geladen.", action: ("Öffnen", { FilesContent.open(u, in: Desk.shared.desktop) }))
    }
    func download(_ d: WKDownload, didFailWithError e: Error, resumeData: Data?) {
        state = "Fehler \((e as NSError).domain) \((e as NSError).code)"
        if let (_, u) = running.removeValue(forKey: ObjectIdentifier(d)) { try? FileManager.default.removeItem(at: u) }
        Desk.shared.desktop.say("Download fehlgeschlagen: \(e.localizedDescription)")
    }
}

/// Leerer Tab mit Lesezeichen.
final class StartPage: UIView {
    private let label = UILabel()
    private var buttons: [DeskButton] = []
    var onOpen: ((URL) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.window
        label.font = Theme.font(15); label.textColor = Theme.dim; label.textAlignment = .center
        addSubview(label); reload()
    }
    required init?(coder: NSCoder) { fatalError() }
    func reload() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = Prefs.bookmarks.prefix(12).map { b in
            let v = DeskButton(title: String((b.last ?? "").prefix(40))) { [weak self] in b.first.flatMap(URL.init(string:)).map { self?.onOpen?($0) } }
            v.isOn = true; addSubview(v)
            return v
        }
        label.text = buttons.isEmpty ? "Tippe eine Adresse oder einen Suchbegriff ein." : "Lesezeichen"
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let columns = max(1, Int(min(bounds.width, 860) / 210)), w = CGFloat(columns) * 210, top = bounds.height * 0.28
        label.frame = CGRect(x: 10, y: top - 40, width: bounds.width - 20, height: 24)
        for (i, b) in buttons.enumerated() { b.frame = CGRect(x: (bounds.width - w) / 2 + CGFloat(i % columns) * 210 + 5, y: top + CGFloat(i / columns) * 44, width: 200, height: 36) }
    }
}
