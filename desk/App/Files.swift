// VibeDesk, Apache-2.0.
import UIKit
import UniformTypeIdentifiers

/// Dateien der App. "Dokumente" ist auch in der iPhone-App "Dateien" sichtbar.
enum FileStore {
    struct Problem: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
    static let fm = FileManager.default
    static let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
    static let support = make(fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].standardizedFileURL)
    static let downloads = make(documents.appendingPathComponent("Downloads", isDirectory: true))
    static let drafts = make(support.appendingPathComponent("Entwuerfe", isDirectory: true))
    static let trash = make(support.appendingPathComponent("Papierkorb", isDirectory: true))
    static let temporary = make(fm.temporaryDirectory.appendingPathComponent("VibeDesk", isDirectory: true))
    static let didChange = Notification.Name("VibeDeskFiles")
    static func changed() { NotificationCenter.default.post(name: didChange, object: nil) }

    private static func make(_ u: URL) -> URL { try? fm.createDirectory(at: u, withIntermediateDirectories: true); return u }

    // iOS verschiebt den App-Ordner bei Updates, gespeichert wird deshalb nur der Weg darin
    static func store(_ u: URL) -> String {
        let p = u.standardizedFileURL.path
        for (tag, base) in [("dok:", documents), ("sup:", support)] where p.hasPrefix(base.path) { return tag + p.dropFirst(base.path.count) }
        return p
    }
    static func resolve(_ s: String) -> URL? {
        let u = s.hasPrefix("dok:") ? URL(fileURLWithPath: documents.path + s.dropFirst(4)) : s.hasPrefix("sup:") ? URL(fileURLWithPath: support.path + s.dropFirst(4)) : URL(fileURLWithPath: s)
        return fm.fileExists(atPath: u.path) ? u : nil
    }
    static func free(_ name: String, in dir: URL) -> URL { dir.appendingPathComponent(FileNames.free(name) { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }) }
    static func modified(_ u: URL) -> Date? { (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
    static func mime(_ u: URL) -> String { UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream" }

    static func readText(_ u: URL) throws -> (String, String.Encoding) {
        let d = try Data(contentsOf: u)
        if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]), let s = String(data: d, encoding: .utf16) { return (s, .utf16) }
        if let s = String(data: d, encoding: .utf8) { return (s, .utf8) }
        guard !d.prefix(4096).contains(0), let s = String(data: d, encoding: .windowsCP1252) else { throw Problem("Das ist keine Textdatei.") }
        return (s, .windowsCP1252)
    }
    static func isText(_ u: URL) -> Bool {
        guard let t = UTType(filenameExtension: u.pathExtension) else { return (try? readText(u)) != nil }
        return (t.conforms(to: .text) && !t.conforms(to: .html) && !t.conforms(to: .rtf)) || t.conforms(to: .json) || t.conforms(to: .xml) && !t.conforms(to: .image) || t.conforms(to: .sourceCode)
    }

    struct Item { var url: URL; var isFolder: Bool; var size: Int; var date: Date }
    static func list(_ dir: URL) throws -> [Item] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        return try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]).map { u in
            let v = try? u.resourceValues(forKeys: keys)
            return Item(url: u, isFolder: v?.isDirectory ?? false, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast)
        }
    }
    static func toTrash(_ u: URL) throws {
        let to = free(u.lastPathComponent, in: trash)
        do { try fm.moveItem(at: u, to: to) } catch { try fm.copyItem(at: u, to: to); try fm.removeItem(at: u) } // anderer Datentraeger
        var from = UserDefaults.standard.dictionary(forKey: "trash") ?? [:]
        from[to.lastPathComponent] = store(u); UserDefaults.standard.set(from, forKey: "trash")
    }
    static func restore(_ u: URL) throws {
        let from = (UserDefaults.standard.dictionary(forKey: "trash") ?? [:])[u.lastPathComponent] as? String ?? ""
        let path = from.hasPrefix("dok:") ? documents.path + from.dropFirst(4) : from
        var dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        if path.isEmpty || !fm.fileExists(atPath: dir.path) { dir = documents }
        try fm.moveItem(at: u, to: free(path.isEmpty ? u.lastPathComponent : (path as NSString).lastPathComponent, in: dir))
    }
    /// Kopiert Dateien von ausserhalb herein, etwa aus "Teilen" oder dem Auswahlfenster des iPhones.
    static func importing(_ urls: [URL], to dir: URL) -> [URL] {
        let done: [URL] = urls.compactMap { u in
            let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
            let to = free(u.lastPathComponent, in: dir)
            return (try? fm.copyItem(at: u, to: to)) == nil ? nil : to
        }
        if !done.isEmpty { changed() }
        return done
    }

    // Freigegebene Ordner von iCloud Drive oder einem USB-Stick
    private static var opened: [Data: URL] = [:]
    static func folders() -> [(Data, URL)] {
        Prefs.folders.compactMap { d in
            if let u = opened[d] { return (d, u) }
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale), u.startAccessingSecurityScopedResource() else { return nil }
            opened[d] = u
            return (d, u)
        }
    }
    static func addFolder(_ u: URL) {
        let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
        if let d = try? u.bookmarkData() { Prefs.folders.append(d); changed() }
    }
    static func removeFolder(_ d: Data) { opened.removeValue(forKey: d)?.stopAccessingSecurityScopedResource(); Prefs.folders.removeAll { $0 == d }; changed() }
}

/// Dateimanager. Mit `pick` dient er auch als Auswahlfenster fuer Hochladen und Oeffnen.
final class FilesContent: DeskContent {
    private static var clipboard: (urls: [URL], cut: Bool, stamp: Int)?
    private let side = DeskList(), list = DeskList(), bar = UIView(), side0 = UIView(), path = UILabel(), empty = UILabel()
    private var back: DeskButton!, up: DeskButton!, tools: UIStackView!, pickButton: DeskButton?
    private var places: [(name: String, symbol: String, url: URL, bookmark: Data?)] = []
    private var dir: URL, history: [URL] = [], items: [FileStore.Item] = []
    private var sort: (key: Int, up: Bool) = (0, true)
    private let pick: String?
    /// Suche in diesem Ordner und allen darunter. `found` ist der einmal eingelesene Bestand.
    private let search = DeskText(singleLine: true, hint: "In diesem Ordner suchen")
    private var isSearching = false, found: [FileStore.Item] = []
    var onPick: (([URL]) -> Void)?

    init(_ p: [String: String]) {
        dir = p["path"].flatMap(FileStore.resolve) ?? FileStore.documents
        pick = p["pick"]
        super.init(frame: .zero)
        bar.backgroundColor = Theme.bar; side0.backgroundColor = Theme.bar.withAlphaComponent(0.55)
        back = DeskButton(symbol: "chevron.left", name: "Zurück") { [weak self] in guard let self, let u = self.history.popLast() else { return }; self.dir = u; self.reload() }
        up = DeskButton(symbol: "arrow.up", name: "Übergeordneter Ordner") { [weak self] in self?.goUp() }
        tools = UIStackView(row: [
            DeskButton(symbol: "magnifyingglass", name: "Dateien suchen") { [weak self] in self?.setSearching(!(self?.isSearching ?? true)) },
            DeskButton(symbol: "folder.badge.plus", name: "Neuer Ordner") { [weak self] in self?.newFolder() },
            DeskButton(symbol: "iphone.and.arrow.forward", name: "Vom iPhone holen") { [weak self] in self?.importMenu() },
            DeskButton(symbol: "square.and.arrow.up", name: "An iPhone-App senden") { [weak self] in self?.share() },
            DeskButton(symbol: "arrow.up.arrow.down", name: "Sortieren") { [weak self] in self?.sortMenu() },
            DeskButton(symbol: "trash", name: "In den Papierkorb") { [weak self] in self?.trash() },
        ])
        path.font = Theme.font(13, .semibold); path.textColor = Theme.text; path.lineBreakMode = .byTruncatingHead
        empty.font = Theme.font(13); empty.textColor = Theme.dim; empty.textAlignment = .center; empty.numberOfLines = 0
        for v in [side0, side, empty, list, bar] { addSubview(v) }
        search.isHidden = true; search.onChange = { [weak self] in self?.reload() }
        for v in [back!, up!, path, search, tools!] { bar.addSubview(v) }
        if pick != nil {
            let b = DeskButton(title: "Auswählen") { [weak self] in self?.choose() }
            b.isProminent = true; pickButton = b; bar.addSubview(b); tools.isHidden = true
        }
        side.opensOnClick = true
        side.onOpen = { [weak self] i in self.flatMap { s in s.places[safe: i].map { s.go($0.url) } } }
        side.onMenu = { [weak self] _ in
            guard let self, let i = self.side.picked.first, let d = self.places[safe: i]?.bookmark, let desktop = self.desktop else { return }
            desktop.showMenu([MenuItem(title: "Aus der Liste entfernen") { FileStore.removeFolder(d) }], at: desktop.pointer)
        }
        list.onOpen = { [weak self] i in self?.open(i) }
        list.onMenu = { [weak self] _ in self?.contextMenu() }
        list.onPick = { [weak self] in self?.refreshBar() }
        if pick == nil { list.onDrag = { [weak self] in guard let self, !self.selection.isEmpty else { return }; self.desktop?.carry(self.selection) } }
        NotificationCenter.default.addObserver(self, selector: #selector(filesChanged), name: FileStore.didChange, object: nil)
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var payload: [String: String] { ["path": FileStore.store(dir)] }
    private var isTrash: Bool { dir.path == FileStore.trash.path }

    override func layoutSubviews() {
        super.layoutSubviews()
        let s: CGFloat = bounds.width > 520 ? 176 : 0, h: CGFloat = 40
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        back.frame = CGRect(x: 8, y: 6, width: 28, height: 28); up.frame = CGRect(x: 38, y: 6, width: 28, height: 28)
        let t: CGFloat = pickButton == nil ? 6 * 32 : 110
        tools.frame = CGRect(x: bounds.width - t - 8, y: 6, width: t, height: 28)
        pickButton?.frame = CGRect(x: bounds.width - 118, y: 6, width: 110, height: 28)
        path.frame = CGRect(x: 76, y: 0, width: max(0, bounds.width - t - 92), height: h)
        search.frame = path.frame.insetBy(dx: 0, dy: 5)
        side0.frame = CGRect(x: 0, y: h, width: s, height: bounds.height - h); side.frame = side0.frame.insetBy(dx: 0, dy: 6)
        list.frame = CGRect(x: s, y: h + 4, width: bounds.width - s, height: bounds.height - h - 4)
        empty.frame = list.frame.insetBy(dx: 30, dy: 30)
    }

    @objc private func filesChanged() { reload() }
    private func reload(select: URL? = nil) {
        places = [("Dokumente", "doc.on.doc", FileStore.documents, nil), ("Downloads", "arrow.down.circle", FileStore.downloads, nil)]
        places += FileStore.folders().map { ($0.1.lastPathComponent, "externaldrive", $0.1, $0.0) }
        places.append(("Papierkorb", "trash", FileStore.trash, nil))
        side.rows = places.map { DeskList.Row(symbol: $0.symbol, title: $0.name) }
        side.pick(places.firstIndex { $0.url.path == dir.path }.map { [$0] } ?? [], notify: false)
        let keep = select.map { [$0] } ?? selection
        if isSearching {
            let q = search.text.trimmingCharacters(in: .whitespaces)
            items = q.isEmpty ? [] : found.filter { $0.url.lastPathComponent.localizedStandardContains(q) }
            empty.text = q.isEmpty ? "Tippe einen Teil des Namens." : "Nichts gefunden."
        } else { do { items = try FileStore.list(dir); empty.text = isTrash ? "Der Papierkorb ist leer." : "Dieser Ordner ist leer." }
        catch { items = []; empty.text = "Der Ordner ist nicht erreichbar." } }
        items.sort { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let r: ComparisonResult
            switch sort.key {
            case 1: r = a.date.compare(b.date)
            case 2: r = a.size < b.size ? .orderedAscending : a.size > b.size ? .orderedDescending : .orderedSame
            default: r = a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent)
            }
            return r == (sort.up ? .orderedAscending : .orderedDescending)
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM.yyyy, HH:mm"
        list.rows = items.map { DeskList.Row(symbol: Self.symbol($0), title: $0.url.lastPathComponent + (isSearching ? "  ·  " + $0.url.deletingLastPathComponent().lastPathComponent : ""), detail: $0.isFolder ? "" : ByteCountFormatter.string(fromByteCount: Int64($0.size), countStyle: .file), trailing: f.string(from: $0.date), tint: $0.isFolder ? nil : Theme.dim) }
        list.pick(Set(items.indices.filter { i in keep.contains { $0.path == items[i].url.path } }), notify: false)
        empty.isHidden = !items.isEmpty
        let name = places.first { $0.url.path == dir.path }?.name ?? dir.lastPathComponent
        title = name; path.text = name
        refreshBar()
    }
    private static func symbol(_ i: FileStore.Item) -> String {
        if i.isFolder { return "folder.fill" }
        guard let t = UTType(filenameExtension: i.url.pathExtension) else { return "doc" }
        return t.conforms(to: .image) ? "photo" : t.conforms(to: .movie) ? "film" : t.conforms(to: .audio) ? "music.note" : t.conforms(to: .pdf) ? "doc.richtext" : t.conforms(to: .archive) ? "archivebox" : t.conforms(to: .text) ? "doc.text" : "doc"
    }
    private func refreshBar() {
        back.isEnabled = !history.isEmpty
        up.isEnabled = !places.contains { $0.url.path == dir.path }
        pickButton?.isEnabled = !selection.isEmpty
    }
    private var selection: [URL] { list.picked.sorted().compactMap { items[safe: $0]?.url } }
    func go(_ u: URL) { setSearching(false); guard u.path != dir.path else { return }; history.append(dir); dir = u; list.pick([], notify: false); reload(); list.contentOffset = .zero }
    private func setSearching(_ on: Bool) {
        guard on != isSearching else { return }
        isSearching = on; search.isHidden = !on; path.isHidden = on; search.isActive = on; search.text = ""; found = []
        reload()
        guard on else { return }
        let start = dir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
            let e = FileManager.default.enumerator(at: start, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            var all: [FileStore.Item] = []
            while let u = e?.nextObject() as? URL, all.count < 50_000 {
                let v = try? u.resourceValues(forKeys: keys)
                all.append(FileStore.Item(url: u, isFolder: v?.isDirectory ?? false, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast))
            }
            DispatchQueue.main.async { guard let self, self.isSearching, self.dir == start else { return }; self.found = all; self.reload() }
        }
    }
    private func goUp() { if up.isEnabled { let old = dir; go(dir.deletingLastPathComponent()); reload(select: old) } }
    private func open(_ i: Int) {
        guard let x = items[safe: i] else { return }
        if x.isFolder { go(x.url) } else if pick != nil { choose() } else if isTrash { desktop?.say("Erst aus dem Papierkorb zurücklegen.") } else if x.url.pathExtension.lowercased() == "zip" { unpack(x.url) } else { Self.open(x.url, in: desktop) }
    }
    static func open(_ u: URL, in d: DesktopView?) { d?.open(FileStore.isText(u) ? .editor : .viewer, payload: ["path": FileStore.store(u)]) }
    private func choose() {
        let u = selection.filter { s in !(items.first { $0.url == s }?.isFolder ?? true) }
        guard !u.isEmpty else { return }
        let done = onPick; onPick = nil
        desktop?.requestClose(windowID); done?(pick == "many" ? u : [u[0]])
    }

    // MARK: Aktionen

    /// Innerhalb der Dateien wird verschoben, wie am PC auf demselben Laufwerk.
    func drop(files: [URL], at p: CGPoint) {
        var to = dir
        let a = convert(p, to: list), b = convert(p, to: side)
        if side.bounds.contains(b), let i = side.row(at: b), let x = places[safe: i] { to = x.url }
        else if list.bounds.contains(a), let i = list.row(at: a), let x = items[safe: i], x.isFolder { to = x.url }
        attempt("Verschieben") {
            setSearching(false)
            for u in files where u.deletingLastPathComponent().path != to.path && u.path != to.path {
                guard !(to.path + "/").hasPrefix(u.path + "/") else { throw FileStore.Problem("Ein Ordner passt nicht in sich selbst.") }
                if to.path == FileStore.trash.path { try FileStore.toTrash(u) } else { try FileStore.fm.moveItem(at: u, to: FileStore.free(u.lastPathComponent, in: to)) }
            }
        }
    }
    private func pack() { let s = selection; desktop?.say("Wird gepackt …"); Zip.pack(s, in: dir) { [weak self] r in self?.zipped(r) } }
    private func unpack(_ u: URL) { desktop?.say("Wird entpackt …"); Zip.unpack(u) { [weak self] r in self?.zipped(r) } }
    private func zipped(_ r: Result<URL, Error>) {
        FileStore.changed()
        switch r {
        case .success(let u): desktop?.say("„\(u.lastPathComponent)“ ist fertig."); if u.deletingLastPathComponent().path == dir.path { reload(select: u) }
        case .failure(let e): desktop?.ask("ZIP hat nicht geklappt", e.localizedDescription, buttons: ["OK"]) { _, _ in }
        }
    }

    private func attempt(_ what: String, _ f: () throws -> Void) {
        do { try f() } catch { desktop?.ask(what + " hat nicht geklappt", error.localizedDescription, buttons: ["OK"]) { _, _ in } }
        FileStore.changed()
    }
    private func newFolder() {
        desktop?.ask("Neuer Ordner", field: "Neuer Ordner", buttons: ["Abbrechen", "Anlegen"]) { [weak self] i, n in
            guard i == 1, let self else { return }
            self.attempt("Anlegen") { try FileStore.fm.createDirectory(at: FileStore.free(n, in: self.dir), withIntermediateDirectories: false) }
        }
    }
    private func rename() {
        guard let u = selection.first else { return }
        desktop?.ask("Umbenennen", field: u.lastPathComponent, buttons: ["Abbrechen", "Umbenennen"]) { [weak self] i, n in
            guard i == 1, let self, FileNames.sanitize(n) != u.lastPathComponent else { return }
            let to = FileStore.free(n, in: u.deletingLastPathComponent())
            self.attempt("Umbenennen") { try FileStore.fm.moveItem(at: u, to: to) }
            self.reload(select: to)
        }
    }
    private func trash() {
        let s = selection
        guard !s.isEmpty else { return }
        if isTrash {
            desktop?.ask("Endgültig löschen?", s.count == 1 ? "„\(s[0].lastPathComponent)“ ist danach weg." : "\(s.count) Objekte sind danach weg.", buttons: ["Abbrechen", "Löschen"]) { [weak self] i, _ in
                if i == 1 { self?.attempt("Löschen") { try s.forEach(FileStore.fm.removeItem(at:)) } }
            }
        } else { attempt("Verschieben in den Papierkorb") { try s.forEach(FileStore.toTrash) } }
    }
    private func share() { let s = selection; if s.isEmpty { desktop?.say("Wähle zuerst eine Datei aus.") } else { Desk.shared.share(s) } }
    private func importMenu() {
        guard let desktop else { return }
        let to = isTrash ? FileStore.documents : dir
        desktop.showMenu([MenuItem(title: "Dateien vom iPhone …") { Desk.shared.importFiles(to: to) }, MenuItem(title: "Fotos vom iPhone …") { Desk.shared.importPhotos(to: to) }, .separator,
                          MenuItem(title: "Ordner einbinden (iCloud, USB-Stick) …") { Desk.shared.addFolder() }], at: desktop.pointer)
    }
    private func sortMenu() {
        guard let desktop else { return }
        desktop.showMenu(["Name", "Datum", "Größe"].enumerated().map { i, n in
            MenuItem(title: n, shortcut: sort.key == i ? (sort.up ? "aufsteigend" : "absteigend") : "", isOn: sort.key == i) { [weak self] in
                guard let self else { return }
                self.sort = (i, self.sort.key == i ? !self.sort.up : i == 0); self.reload()
            }
        }, at: desktop.pointer)
    }
    private func clip(cut: Bool) { let s = selection; guard !s.isEmpty else { return }; Self.clipboard = (s, cut, UIPasteboard.general.changeCount); desktop?.say(s.count == 1 ? "„\(s[0].lastPathComponent)“ gemerkt." : "\(s.count) Objekte gemerkt.") }
    override func paste() {
        if isSearching { if let s = UIPasteboard.general.string { search.insert(s) }; return }
        guard !isTrash else { return }
        // Was zuletzt kopiert wurde, zaehlt: eine Datei von hier oder etwas aus einer iPhone-App
        if let c = Self.clipboard, c.stamp == UIPasteboard.general.changeCount {
            attempt("Einfügen") {
                for u in c.urls {
                    if c.cut, u.deletingLastPathComponent().path == dir.path { continue }
                    guard !(dir.path + "/").hasPrefix(u.path + "/") else { throw FileStore.Problem("Ein Ordner passt nicht in sich selbst.") }
                    let to = FileStore.free(u.lastPathComponent, in: dir)
                    if c.cut { try FileStore.fm.moveItem(at: u, to: to) } else { try FileStore.fm.copyItem(at: u, to: to) }
                }
                if c.cut { Self.clipboard = nil }
            }
        } else if UIPasteboard.general.hasImages, let d = UIPasteboard.general.image?.pngData() {
            attempt("Einfügen") { try d.write(to: FileStore.free("Bild.png", in: dir)) }
        } else if let s = UIPasteboard.general.string {
            attempt("Einfügen") { try s.write(to: FileStore.free("Text.txt", in: dir), atomically: true, encoding: .utf8) }
        }
    }
    override func copy(cut: Bool) { clip(cut: cut) }
    private func contextMenu() {
        guard let desktop else { return }
        let s = selection, one = s.count == 1
        if isTrash {
            desktop.showMenu([MenuItem(title: "Zurücklegen", isEnabled: !s.isEmpty) { [weak self] in self?.attempt("Zurücklegen") { try s.forEach(FileStore.restore) } }, MenuItem(title: "Endgültig löschen …", isEnabled: !s.isEmpty) { [weak self] in self?.trash() }, .separator,
                              MenuItem(title: "Papierkorb leeren …", isEnabled: !items.isEmpty) { [weak self] in self?.list.selectAllRows(); self?.trash() }], at: desktop.pointer)
            return
        }
        var m: [MenuItem] = []
        if one, let i = list.picked.first {
            m += [MenuItem(title: "Öffnen", shortcut: "↩") { [weak self] in self?.open(i) }]
            if !(items[safe: i]?.isFolder ?? true) { m += [MenuItem(title: "Im Texteditor öffnen") { [weak self] in self?.desktop?.open(.editor, payload: ["path": FileStore.store(s[0])]) }] }
            m += [MenuItem(title: "Umbenennen …", shortcut: "F2") { [weak self] in self?.rename() }]
        }
        if one, s[0].pathExtension.lowercased() == "zip" { m += [MenuItem(title: "Entpacken") { [weak self] in self?.unpack(s[0]) }] }
        if !s.isEmpty {
            m += [MenuItem(title: "Als ZIP packen") { [weak self] in self?.pack() }, MenuItem(title: "Kopieren", shortcut: "⌘C") { [weak self] in self?.clip(cut: false) }, MenuItem(title: "Ausschneiden", shortcut: "⌘X") { [weak self] in self?.clip(cut: true) },
                  MenuItem(title: "An iPhone-App senden …") { [weak self] in self?.share() }, MenuItem(title: "In den Papierkorb", shortcut: "⌘⌫") { [weak self] in self?.trash() }, .separator]
        }
        m += [MenuItem(title: "Einfügen", shortcut: "⌘V") { [weak self] in self?.paste() }, MenuItem(title: "Neuer Ordner …") { [weak self] in self?.newFolder() }]
        desktop.showMenu(m, at: desktop.pointer)
    }
    private var typed = "", typedAt = Date.distantPast
    override func text(_ s: String) {
        if isSearching { search.insert(s); return }
        if Date().timeIntervalSince(typedAt) > 0.8 { typed = "" }
        typed += s.lowercased(); typedAt = Date()
        if let i = items.firstIndex(where: { $0.url.lastPathComponent.lowercased().hasPrefix(typed) }) { list.pick([i]) }
    }
    override func key(_ k: KeyStroke) -> Bool {
        if k.isShortcut("f") { setSearching(true); return true }
        if isSearching {
            if k.key == "Escape" { setSearching(false); return true }
            if ["ArrowUp", "ArrowDown", "Enter"].contains(k.key) { if k.key == "Enter", list.picked.isEmpty { list.pick([0]) }; return list.key(k) }
            return search.key(k)
        }
        if k.key == "Backspace" || k.key == "Delete" { if k.isCommand || k.key == "Delete" { trash() } else { goUp() }; return true }
        if k.key == "ArrowUp", k.isCommand { goUp(); return true }
        if k.key == "F2" { rename(); return true }
        if k.isShortcut("a") { list.selectAllRows(); return true }
        if k.isShortcut("n") { desktop?.open(.files); return true }
        if k.isShortcut("n", shift: true) { newFolder(); return true }
        return list.key(k)
    }
}

extension FilesContent: FileDropTarget {}
extension WebSurface: FileDropTarget { func drop(files: [URL], at p: CGPoint) { drop(files, at: p) } }
