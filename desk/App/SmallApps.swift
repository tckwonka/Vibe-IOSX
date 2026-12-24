// VibeDesk, Apache-2.0.
import UIKit
import Compression

// MARK: Notizen

/// Jede Notiz ist eine Textdatei in "Dokumente/Notizen" und wird beim Tippen gesichert.
final class NotesContent: DeskContent {
    private static let folder: URL = { let u = FileStore.documents.appendingPathComponent("Notizen", isDirectory: true); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    private let list = DeskList(rowHeight: 34), area = DeskText(singleLine: false, font: Theme.font(15), hint: "Notiz schreiben"), side = UIView()
    private var add: DeskButton!, bin: DeskButton!
    private var notes: [FileStore.Item] = [], current: URL?, stamp: Date?, timer: Timer?, isDirty = false

    init(_ p: [String: String]) {
        super.init(frame: .zero)
        title = "Notizen"; side.backgroundColor = Theme.bar.withAlphaComponent(0.55)
        add = DeskButton(symbol: "square.and.pencil", name: "Neue Notiz") { [weak self] in self?.new() }
        bin = DeskButton(symbol: "trash", name: "Notiz löschen") { [weak self] in self?.remove() }
        for v in [side, list, add!, bin!, area] { addSubview(v) }
        list.onPick = { [weak self] in if let self, let i = self.list.picked.first { self.show(self.notes[i].url) } }
        area.onChange = { [weak self] in self?.changed() }
        NotificationCenter.default.addObserver(self, selector: #selector(filesChanged), name: FileStore.didChange, object: nil)
        reload()
        show(p["path"].flatMap(FileStore.resolve) ?? notes.first?.url)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var payload: [String: String] { save(); return current.map { ["path": FileStore.store($0)] } ?? [:] }
    override func layoutSubviews() {
        super.layoutSubviews()
        let s: CGFloat = min(220, bounds.width * 0.38)
        side.frame = CGRect(x: 0, y: 0, width: s, height: bounds.height)
        add.frame = CGRect(x: 8, y: 6, width: 28, height: 28); bin.frame = CGRect(x: 40, y: 6, width: 28, height: 28)
        list.frame = CGRect(x: 0, y: 40, width: s, height: bounds.height - 40)
        area.frame = CGRect(x: s, y: 0, width: bounds.width - s, height: bounds.height)
    }
    @objc private func filesChanged() { reload() }
    private func reload() {
        notes = ((try? FileStore.list(Self.folder)) ?? []).filter { !$0.isFolder && $0.url.pathExtension == "txt" }.sorted { $0.date > $1.date }
        list.rows = notes.map { DeskList.Row(symbol: "note.text", title: $0.url.deletingPathExtension().lastPathComponent) }
        list.pick(notes.firstIndex { $0.url.path == current?.path }.map { [$0] } ?? [], notify: false)
    }
    private func show(_ u: URL?) {
        guard u?.path != current?.path || u == nil else { return }
        save()
        current = u; stamp = u.flatMap(FileStore.modified); isDirty = false
        area.text = u.flatMap { try? FileStore.readText($0).0 } ?? ""
        reload()
    }
    private func new() { save(); current = nil; isDirty = false; area.text = ""; list.pick([], notify: false) }
    private func changed() {
        isDirty = true; timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in self?.save() }
    }
    private func save() {
        timer?.invalidate()
        guard isDirty, !(current == nil && area.text.isEmpty) else { return }
        isDirty = false
        // Der Dateiname kommt aus der ersten Zeile und bleibt danach
        let first = area.text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(50)) } ?? "Notiz"
        var to = current ?? FileStore.free(FileNames.sanitize(first) + ".txt", in: Self.folder)
        // Inzwischen in der App "Dateien" geaendert: beide Fassungen behalten
        if current != nil, let now = FileStore.modified(to), let stamp, abs(now.timeIntervalSince(stamp)) > 0.01 { to = FileStore.free(to.lastPathComponent, in: Self.folder) }
        do { try Data(area.text.utf8).write(to: to, options: .atomic); current = to; stamp = FileStore.modified(to); reload() }
        catch { isDirty = true; desktop?.say("Notiz nicht gesichert: \(error.localizedDescription)") }
    }
    private func remove() { guard let u = current else { return }; timer?.invalidate(); isDirty = false; try? FileStore.toTrash(u); current = nil; reload(); show(notes.first?.url); desktop?.say("Notiz liegt im Papierkorb.") }
    override func focusChanged(_ f: Bool) { area.isActive = f; if !f { save() } }
    override func closed() { save() }
    override func key(_ k: KeyStroke) -> Bool { if k.isShortcut("n") { new(); return true }; if k.isShortcut("s") { save(); return true }; return area.key(k) }
    override func text(_ s: String) { area.insert(s) }
    override func copy(cut: Bool) { if let s = cut ? area.cut() : area.copied() { UIPasteboard.general.string = s } }
    override func paste() { if let s = UIPasteboard.general.string { area.insert(s, typing: false) } }
}

// MARK: Rechner

final class CalculatorContent: DeskContent {
    private let field = DeskText(singleLine: true, font: .monospacedDigitSystemFont(ofSize: 24, weight: .regular), hint: "0"), result = UILabel(), log = UILabel()
    private var buttons: [DeskButton] = [], lines: [String] = []
    init() {
        super.init(frame: .zero)
        title = "Rechner"
        result.font = .monospacedDigitSystemFont(ofSize: 17, weight: .medium); result.textColor = Theme.accent; result.textAlignment = .right
        log.font = Theme.font(12); log.textColor = Theme.dim; log.numberOfLines = 3; log.textAlignment = .right; log.lineBreakMode = .byTruncatingHead
        for v in [log, field, result] { addSubview(v) }
        for t in ["C", "(", ")", "÷", "7", "8", "9", "×", "4", "5", "6", "−", "1", "2", "3", "+", "0", ",", "%", "="] {
            let b = DeskButton(title: t, size: 17) { [weak self] in self?.press(t) }
            b.isProminent = t == "="; b.isOn = "÷×−+".contains(t)
            buttons.append(b); addSubview(b)
        }
        field.onChange = { [weak self] in self?.update() }
        field.onSubmit = { [weak self] in self?.finish() }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width - 24, top: CGFloat = 146, bw = (w - 18) / 4, bh = max(28, (bounds.height - top - 12 - 24) / 5)
        log.frame = CGRect(x: 12, y: 6, width: w, height: 50); field.frame = CGRect(x: 12, y: 60, width: w, height: 44); result.frame = CGRect(x: 12, y: 110, width: w - 8, height: 26)
        for (i, b) in buttons.enumerated() { b.frame = CGRect(x: 12 + CGFloat(i % 4) * (bw + 6), y: top + CGFloat(i / 4) * (bh + 6), width: bw, height: bh) }
    }
    private func update() { let v = Calculator.evaluate(field.text); result.text = v.map { "= " + Calculator.format($0) } ?? "" }
    private func press(_ t: String) { if t == "=" { finish() } else if t == "C" { field.text = ""; update() } else { field.insert(t) } }
    private func finish() {
        guard let v = Calculator.evaluate(field.text) else { desktop?.say("Diese Rechnung ist unvollständig."); return }
        let s = Calculator.format(v)
        lines.append("\(field.text) = \(s)"); log.text = lines.suffix(3).joined(separator: "\n")
        field.text = s; _ = field.key(KeyStroke(key: "End")); update()
    }
    override func focusChanged(_ f: Bool) { field.isActive = f }
    override func key(_ k: KeyStroke) -> Bool { if k.key == "Escape" { field.text = ""; update(); return true }; return field.key(k) }
    override func text(_ s: String) { if s == "=" { finish() } else { field.insert(s) } }
    override func copy(cut: Bool) { UIPasteboard.general.string = field.copied() ?? Calculator.evaluate(field.text).map(Calculator.format) ?? field.text }
    override func paste() { if let s = UIPasteboard.general.string { field.insert(s) } }
}

// MARK: ZIP

enum Zip {
    /// Entpackt in einen neuen Ordner neben dem Archiv. Laeuft im Hintergrund.
    static func unpack(_ u: URL, done: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { () throws -> URL in
                let z = try ZipArchive(Data(contentsOf: u, options: .mappedIfSafe)), dir = u.deletingLastPathComponent()
                let space = (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
                guard Int64(z.totalSize) + 200_000_000 < space else { throw FileStore.Problem("Dafür ist nicht genug Speicher frei.") }
                let to = FileStore.free(u.deletingPathExtension().lastPathComponent, in: dir)
                do {
                    try FileStore.fm.createDirectory(at: to, withIntermediateDirectories: false)
                    for e in z.entries {
                        let f = e.path.reduce(to) { $0.appendingPathComponent($1) }
                        try FileStore.fm.createDirectory(at: e.isFolder ? f : f.deletingLastPathComponent(), withIntermediateDirectories: true)
                        if e.isFolder { continue }
                        try autoreleasepool { try inflate(z.packed(e), e).write(to: f) }
                    }
                } catch { try? FileStore.fm.removeItem(at: to); throw error }
                return to
            }
            DispatchQueue.main.async { done(r) }
        }
    }
    private static func inflate(_ d: Data, _ e: ZipArchive.Entry) throws -> Data {
        var out = d
        if e.method == 8, e.size > 0 {
            guard e.size < 2_000_000_000 else { throw FileStore.Problem("„\(e.path.last!)“ ist zu groß.") }
            out = Data(count: e.size)
            let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in
                compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, e.size, i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB)
            } }
            guard n == e.size else { throw FileStore.Problem("„\(e.path.last!)“ ist beschädigt.") }
        } else if e.method != 0 && e.size > 0 { throw FileStore.Problem("Diese Art der Kompression geht noch nicht.") }
        guard ZipArchive.crc(out) == e.crc else { throw FileStore.Problem("„\(e.path.last!)“ ist beschädigt.") }
        return out
    }
    /// iOS packt einen Ordner selbst, wenn man ihn "zum Hochladen" oeffnet.
    static func pack(_ urls: [URL], in dir: URL, done: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let name = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Archiv"
            let base = FileStore.temporary.appendingPathComponent(UUID().uuidString, isDirectory: true), box = base.appendingPathComponent(name, isDirectory: true)
            let r = Result { () throws -> URL in
                defer { try? FileStore.fm.removeItem(at: base) }
                try FileStore.fm.createDirectory(at: box, withIntermediateDirectories: true)
                for u in urls { try FileStore.fm.copyItem(at: u, to: box.appendingPathComponent(u.lastPathComponent)) }
                let to = FileStore.free(name + ".zip", in: dir)
                var problem: NSError?, inner: Error?
                NSFileCoordinator().coordinate(readingItemAt: box, options: .forUploading, error: &problem) { z in do { try FileStore.fm.copyItem(at: z, to: to) } catch { inner = error } }
                if let e = problem ?? inner { throw e }
                return to
            }
            DispatchQueue.main.async { done(r) }
        }
    }
}
