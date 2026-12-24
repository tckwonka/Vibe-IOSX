// VibeDesk, Apache-2.0. Bausteine der Oberflaeche.
//
// Auf dem Monitor kommen keine UIKit-Beruehrungen an. Jede bedienbare Ansicht nimmt deshalb `PointerTarget` an und
// bekommt Zeigerereignisse vom Desktop. Ohne Monitor laufen Beruehrungen auf dem iPhone durch dieselben Wege.
import UIKit

/// Nimmt Dateien an, die der Nutzer darauf fallen laesst.
protocol FileDropTarget: UIView { func drop(files: [URL], at p: CGPoint) }

enum Cursor: Equatable { case arrow, hand, text, horizontal, vertical, diagonalDown, diagonalUp, cross, move, none }

protocol PointerTarget: UIView {
    /// Nach `down` gehen alle Ereignisse bis `up` an dieselbe Ansicht. `p` liegt in ihren Koordinaten.
    func pointer(_ e: PointerEvent, at p: CGPoint)
    /// nil: Der Zeiger hat die Ansicht verlassen.
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor
    /// false: nicht zustaendig, die Ansicht darunter ist dran.
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool
}
extension PointerTarget {
    func pointer(_ e: PointerEvent, at p: CGPoint) {}
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor { .arrow }
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool { false }
}

/// Knopf mit Symbol oder Text.
final class DeskButton: UIView, PointerTarget {
    private let image = UIImageView(), label = UILabel()
    var action: (() -> Void)?
    /// Rechtsklick, Punkt in Knopfkoordinaten
    var secondary: ((CGPoint) -> Void)?
    var isOn = false { didSet { refresh() } }
    var isEnabled = true { didSet { refresh() } }
    var isProminent = false { didSet { refresh() } }
    private var isHovered = false { didSet { refresh() } }
    private var isPressed = false { didSet { refresh() } }

    /// Platz rechts vom Text, etwa fuer ein Schliessen-Kreuz.
    var trailing: CGFloat = 0 { didSet { if trailing != oldValue { setNeedsLayout() } } }
    var title: String? { didSet { label.text = title; accessibilityLabel = title ?? accessibilityLabel; setNeedsLayout() } }

    init(symbol: String? = nil, title: String? = nil, name: String? = nil, size: CGFloat = 13, action: (() -> Void)? = nil) {
        super.init(frame: .zero)
        self.action = action
        self.title = title
        if let symbol { setSymbol(symbol, size: size + 1) }
        label.text = title; label.font = Theme.font(size, .medium); label.textAlignment = .center
        image.contentMode = .center
        layer.cornerRadius = 6; layer.cornerCurve = .continuous
        addSubview(image); addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = name ?? title
        accessibilityIdentifier = name ?? title
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func setSymbol(_ s: String, size: CGFloat = 14) {
        image.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium))
    }
    override var intrinsicContentSize: CGSize {
        let text = label.text?.isEmpty == false ? label.intrinsicContentSize.width : 0
        return CGSize(width: max(28, text + (image.image == nil ? 0 : 20) + (text > 0 ? 20 : 8)), height: 28)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if label.text?.isEmpty ?? true { image.frame = bounds; label.frame = .zero }
        else if image.image == nil { label.frame = CGRect(x: 4, y: 0, width: max(0, bounds.width - 8 - trailing), height: bounds.height) }
        else {
            let w = min(label.intrinsicContentSize.width, bounds.width - 30), x = (bounds.width - w - 20) / 2
            image.frame = CGRect(x: x, y: 0, width: 16, height: bounds.height)
            label.frame = CGRect(x: x + 20, y: 0, width: w, height: bounds.height)
        }
    }
    private func refresh() {
        let c: UIColor = isProminent ? .white : isOn ? Theme.accent : Theme.text
        image.tintColor = c; label.textColor = c
        alpha = isEnabled ? 1 : 0.35
        backgroundColor = isProminent ? Theme.accent.withAlphaComponent(isPressed ? 0.7 : isHovered ? 0.88 : 1)
            : isPressed && isHovered ? Theme.line : isHovered || isOn ? Theme.hover : .clear
    }
    func pointer(_ e: PointerEvent, at p: CGPoint) {
        guard isEnabled else { return }
        switch (e.phase, e.button) {
        case (.down, .left): isPressed = true
        case (.up, .left):
            let hit = isPressed && bounds.insetBy(dx: -4, dy: -4).contains(p)
            isPressed = false
            if hit { action?() }
        case (.up, .right): secondary?(p)
        default: break
        }
    }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor { isHovered = p != nil && isEnabled; return .arrow }
    override func accessibilityActivate() -> Bool { action?(); return true }
}

extension UIStackView {
    convenience init(row: [UIView], spacing: CGFloat = 4) {
        self.init(arrangedSubviews: row)
        self.spacing = spacing; alignment = .center
    }
}
extension UIView {
    /// Fuellt den Rest einer Zeile.
    static var spacer: UIView {
        let v = UIView()
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }
    func shadow(_ radius: CGFloat, _ opacity: Float) {
        layer.shadowColor = UIColor.black.cgColor; layer.shadowRadius = radius; layer.shadowOpacity = opacity
        layer.shadowOffset = CGSize(width: 0, height: radius / 3)
    }
}

// MARK: Menues

struct MenuItem {
    var title: String
    var shortcut = ""
    var isOn = false
    var isEnabled = true
    var isSeparator = false
    var action: () -> Void = {}
    static var separator: MenuItem { MenuItem(title: "", isSeparator: true) }
}

/// Aufklappendes Menue, auch fuer Auswahllisten auf Webseiten. Bedienbar mit Zeiger und Pfeiltasten.
final class MenuView: UIView, PointerTarget {
    private let items: [MenuItem], scroll = UIScrollView(), highlight = UIView()
    private var rows: [CGRect] = [], index: Int?
    private var typed = "", typedAt = Date.distantPast
    let onClose: () -> Void
    private let ticks: Bool

    init(_ items: [MenuItem], minWidth: CGFloat, maxHeight: CGFloat, onClose: @escaping () -> Void) {
        self.items = items; self.onClose = onClose
        ticks = items.contains(where: \.isOn)
        super.init(frame: .zero)
        accessibilityIdentifier = "Menue"
        let font = Theme.font(13), left: CGFloat = ticks ? 26 : 12
        var width = minWidth, y: CGFloat = 5
        for i in items {
            let w = (i.title as NSString).size(withAttributes: [.font: font]).width + (i.shortcut as NSString).size(withAttributes: [.font: font]).width
            width = max(width, min(460, w + left + (i.shortcut.isEmpty ? 16 : 46)))
        }
        highlight.backgroundColor = Theme.accent; highlight.layer.cornerRadius = 5; highlight.isHidden = true
        scroll.addSubview(highlight)
        for i in items {
            let r = CGRect(x: 5, y: y, width: width - 10, height: i.isSeparator ? 9 : 25)
            rows.append(r); y = r.maxY
            if i.isSeparator {
                let l = UIView(frame: CGRect(x: 12, y: r.midY, width: width - 24, height: 1)); l.backgroundColor = Theme.line
                scroll.addSubview(l); continue
            }
            let t = UILabel(frame: CGRect(x: left, y: r.minY, width: width - left - 12, height: r.height))
            t.text = i.title; t.font = font; t.textColor = i.isEnabled ? Theme.text : Theme.dim; t.lineBreakMode = .byTruncatingTail
            t.accessibilityIdentifier = i.title
            scroll.addSubview(t)
            if i.isOn {
                let m = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
                m.tintColor = Theme.accent; m.contentMode = .center; m.frame = CGRect(x: 7, y: r.minY, width: 16, height: r.height)
                scroll.addSubview(m)
            }
            if !i.shortcut.isEmpty {
                let s = UILabel(frame: CGRect(x: width - 120, y: r.minY, width: 106, height: r.height))
                s.text = i.shortcut; s.font = font; s.textColor = Theme.dim; s.textAlignment = .right
                scroll.addSubview(s)
            }
        }
        let height = min(maxHeight, y + 5)
        frame = CGRect(x: 0, y: 0, width: width, height: height)
        scroll.frame = bounds; scroll.contentSize = CGSize(width: width, height: y + 5)
        scroll.layer.cornerRadius = 9; scroll.clipsToBounds = true
        backgroundColor = Theme.window; layer.cornerRadius = 9
        layer.borderWidth = 0.5; layer.borderColor = UIColor(white: 0.5, alpha: 0.4).cgColor
        shadow(14, 0.3)
        addSubview(scroll)
        if let on = items.firstIndex(where: \.isOn) { reveal(on) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func reveal(_ i: Int) { scroll.scrollRectToVisible(rows[i].insetBy(dx: 0, dy: -5), animated: false) }
    private func set(_ i: Int?) {
        index = i
        highlight.isHidden = i == nil
        if let i { highlight.frame = rows[i] }
        highlight.alpha = 0.35
    }
    private func row(at p: CGPoint) -> Int? {
        let q = CGPoint(x: p.x, y: p.y + scroll.contentOffset.y)
        return bounds.contains(p) ? rows.indices.first { rows[$0].contains(q) && !items[$0].isSeparator && items[$0].isEnabled } : nil
    }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor { set(p.flatMap(row(at:))); return .arrow }
    func pointer(_ e: PointerEvent, at p: CGPoint) {
        if e.phase == .move { set(row(at: p)) }
        if e.phase == .up, let i = row(at: p) { choose(i) }
    }
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool { scroll.scrollBy(d); return true }
    private func choose(_ i: Int) { onClose(); items[i].action() }

    func key(_ k: KeyStroke) {
        let usable = rows.indices.filter { !items[$0].isSeparator && items[$0].isEnabled }
        switch k.key {
        case "Escape": onClose()
        case "Enter": if let index { choose(index) } else { onClose() }
        case "ArrowDown", "ArrowUp":
            guard !usable.isEmpty else { return }
            let down = k.key == "ArrowDown", start = index ?? items.firstIndex(where: \.isOn)
            let next = down ? usable.first { $0 > start ?? -1 } ?? usable[0] : usable.last { $0 < start ?? .max } ?? usable.last!
            set(next); reveal(next)
        default: break
        }
    }
    func text(_ s: String) {
        if Date().timeIntervalSince(typedAt) > 0.8 { typed = "" }
        typed += s.lowercased(); typedAt = Date()
        if let i = items.firstIndex(where: { !$0.isSeparator && $0.isEnabled && $0.title.lowercased().hasPrefix(typed) }) { set(i); reveal(i) }
    }
}

extension UIScrollView {
    /// Verschiebt den Inhalt innerhalb seiner Grenzen. Liefert, ob sich etwas bewegt hat.
    @discardableResult
    func scrollBy(_ d: CGPoint) -> Bool {
        let i = adjustedContentInset, old = contentOffset
        let maxX = max(-i.left, contentSize.width + i.right - bounds.width), maxY = max(-i.top, contentSize.height + i.bottom - bounds.height)
        contentOffset = CGPoint(x: min(max(old.x + d.x, -i.left), maxX), y: min(max(old.y + d.y, -i.top), maxY))
        return contentOffset != old
    }
}

// MARK: Liste

/// Zeilenliste mit Mehrfachauswahl. UITableView verwendet die Zeilen wieder, das haelt auch grosse Ordner fluessig.
final class DeskList: UITableView, PointerTarget, UITableViewDataSource {
    struct Row { var symbol: String; var title: String; var detail = ""; var trailing = ""; var tint: UIColor? = nil }
    var rows: [Row] = [] { didSet { picked = picked.filter { $0 < rows.count }; reloadData() } }
    private(set) var picked: Set<Int> = []
    private var lead: Int?, hovered: Int?
    var onPick: (() -> Void)?
    var onOpen: ((Int) -> Void)?
    var onMenu: ((CGPoint) -> Void)?
    var opensOnClick = false
    /// Der Nutzer zieht Zeilen heraus.
    var onDrag: (() -> Void)?
    private var pressedAt: CGPoint?, late: Int?

    init(rowHeight: CGFloat = 30) {
        super.init(frame: .zero, style: .plain)
        self.rowHeight = rowHeight
        dataSource = self; separatorStyle = .none; backgroundColor = .clear; allowsSelection = false
        contentInsetAdjustmentBehavior = .never
        register(Cell.self, forCellReuseIdentifier: "c")
    }
    required init?(coder: NSCoder) { fatalError() }

    func pick(_ s: Set<Int>, notify: Bool = true) {
        picked = s
        if s.count == 1, let i = s.first, i < rows.count { lead = i; scrollRectToVisible(rectForRow(at: IndexPath(row: i, section: 0)), animated: false) }
        repaint()
        if notify { onPick?() }
    }
    private func repaint() { for c in visibleCells { paint(c, indexPath(for: c)?.row ?? -1) } }
    private func paint(_ c: UITableViewCell, _ i: Int) { (c as? Cell)?.box.backgroundColor = picked.contains(i) ? Theme.selection : hovered == i ? Theme.hover : .clear }

    func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { rows.count }
    func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "c", for: i) as! Cell
        c.set(rows[i.row]); paint(c, i.row)
        return c
    }
    func row(at p: CGPoint) -> Int? { index(p) }
    private func index(_ p: CGPoint) -> Int? { indexPathForRow(at: CGPoint(x: bounds.midX, y: p.y))?.row }

    // UITableView misst in Inhaltskoordinaten, `convert` rechnet den Versatz schon ein
    func pointer(_ e: PointerEvent, at p: CGPoint) {
        if e.phase == .move, let a = pressedAt, hypot(p.x - a.x, p.y - a.y) > 6 { pressedAt = nil; late = nil; onDrag?(); return }
        if e.phase == .up, e.button == .left { if let late { pick([late]) }; pressedAt = nil; late = nil; return }
        guard e.phase == .down || (e.phase == .up && e.button == .right) else { return }
        let i = index(p)
        if e.phase == .down, e.button == .left, onDrag != nil, i != nil { pressedAt = p }
        if e.phase == .up { onMenu?(p); return }
        if e.button == .right { if let i, !picked.contains(i) { pick([i]) } else if i == nil { pick([]) }; return }
        guard let i else { pick([]); return }
        if e.modifiers.contains(.command) || e.modifiers.contains(.control) {
            var s = picked; if s.remove(i) == nil { s.insert(i) }
            lead = i; picked = s; repaint(); onPick?()
        } else if e.modifiers.contains(.shift), let lead {
            picked = Set(min(lead, i)...max(lead, i)); repaint(); onPick?()
        } else if picked.contains(i), picked.count > 1, e.clicks == 1 { late = i } // vielleicht zieht er alle
        else { pick([i]) }
        if e.clicks == 2 || opensOnClick { onOpen?(i) }
    }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor {
        let i = p.flatMap(index)
        if i != hovered { hovered = i; repaint() }
        return .arrow
    }
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool { scrollBy(d); return true }

    func key(_ k: KeyStroke) -> Bool {
        guard !rows.isEmpty else { return false }
        switch k.key {
        case "ArrowDown" where !k.isCommand: pick([min(rows.count - 1, (lead.map { $0 + 1 }) ?? 0)])
        case "ArrowUp" where !k.isCommand: pick([max(0, (lead ?? 1) - 1)])
        case "Home": pick([0])
        case "End": pick([rows.count - 1])
        case "Enter": guard picked.count == 1, let i = picked.first else { return false }; onOpen?(i)
        default: return false
        }
        return true
    }
    func selectAllRows() { picked = Set(rows.indices); repaint(); onPick?() }

    private final class Cell: UITableViewCell {
        let box = UIView(), icon = UIImageView(), title = UILabel(), detail = UILabel(), trailing = UILabel()
        override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
            super.init(style: style, reuseIdentifier: reuseIdentifier)
            backgroundColor = .clear; box.layer.cornerRadius = 6; icon.contentMode = .center
            title.font = Theme.font(13); title.textColor = Theme.text; title.lineBreakMode = .byTruncatingMiddle
            for l in [detail, trailing] { l.font = Theme.font(12); l.textColor = Theme.dim; l.textAlignment = .right }
            contentView.addSubview(box)
            for v in [icon, title, detail, trailing] { box.addSubview(v) }
        }
        required init?(coder: NSCoder) { fatalError() }
        func set(_ r: Row) {
            icon.image = UIImage(systemName: r.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
            icon.tintColor = r.tint ?? Theme.accent
            title.text = r.title; detail.text = r.detail; trailing.text = r.trailing
            title.accessibilityIdentifier = r.title
            setNeedsLayout()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            box.frame = contentView.bounds.insetBy(dx: 6, dy: 1)
            let h = box.bounds.height, w = box.bounds.width
            icon.frame = CGRect(x: 4, y: 0, width: 24, height: h)
            let t: CGFloat = trailing.text?.isEmpty == false && w > 380 ? 150 : 0, d: CGFloat = detail.text?.isEmpty == false && w > 260 ? 90 : 0
            trailing.frame = CGRect(x: w - t - 8, y: 0, width: t, height: h)
            detail.frame = CGRect(x: w - t - d - 8, y: 0, width: d, height: h)
            title.frame = CGRect(x: 34, y: 0, width: w - 34 - t - d - 14, height: h)
        }
    }
}

// MARK: Textfeld

/// Textansicht fuer den Monitor. UITextView setzt nur den Text, Schreibmarke und Markierung zeichnen wir selbst,
/// weil iOS sie ohne Tastaturfokus nicht zeigt.
final class DeskText: UIView, PointerTarget, UITextViewDelegate {
    private(set) var engine: TextEngine
    let view: UITextView
    private let caret = UIView(), marks = CAShapeLayer(), hint = UILabel()
    private let single: Bool
    private var dragOrigin: Int?, goalX: CGFloat?
    var isActive = false { didSet { refresh() } }
    var isSecure = false
    var onChange: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onFocusRequest: (() -> Void)?
    var font: UIFont { didSet { restyle() } }

    init(singleLine: Bool, font: UIFont = Theme.font(14), hint text: String = "") {
        single = singleLine; self.font = font
        engine = TextEngine(); engine.singleLine = singleLine
        view = UITextView(usingTextLayoutManager: false)
        super.init(frame: .zero)
        view.isEditable = false; view.isSelectable = false; view.backgroundColor = .clear
        view.contentInsetAdjustmentBehavior = .never
        view.textContainer.lineFragmentPadding = 0
        view.layoutManager.allowsNonContiguousLayout = true
        view.textContainerInset = singleLine ? .zero : UIEdgeInsets(top: 12, left: 14, bottom: 40, right: 14)
        if singleLine {
            view.textContainer.maximumNumberOfLines = 1; view.textContainer.lineBreakMode = .byClipping
            view.textContainer.widthTracksTextView = false; view.textContainer.size = CGSize(width: 100_000, height: 100)
            backgroundColor = Theme.field; layer.cornerRadius = 7
        }
        view.isAccessibilityElement = true
        caret.backgroundColor = Theme.accent; caret.isHidden = true
        hint.text = text; hint.font = font; hint.textColor = Theme.dim
        view.layer.insertSublayer(marks, at: 0)
        addSubview(view); view.addSubview(caret); addSubview(hint)
        restyle()
    }
    required init?(coder: NSCoder) { fatalError() }

    var text: String {
        get { engine.string }
        set {
            engine = TextEngine(newValue); engine.singleLine = single
            restyle(); view.contentOffset = .zero; refresh()
        }
    }
    private var attributes: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: Theme.text] }
    private func restyle() {
        view.textStorage.setAttributedString(NSAttributedString(string: shown(engine.string), attributes: attributes))
        hint.font = font
        setNeedsLayout(); refresh()
    }
    private func shown(_ s: String) -> String { isSecure ? String(repeating: "•", count: (s as NSString).length) : s }

    override func layoutSubviews() {
        super.layoutSubviews()
        if single {
            let h = ceil(font.lineHeight)
            view.frame = CGRect(x: 9, y: ((bounds.height - h) / 2).rounded(), width: max(0, bounds.width - 18), height: h)
        } else { view.frame = bounds }
        hint.frame = single ? view.frame : CGRect(x: 14, y: 12, width: bounds.width - 28, height: ceil(font.lineHeight))
        refresh()
    }
    override func traitCollectionDidChange(_ t: UITraitCollection?) { super.traitCollectionDidChange(t); refresh() }

    // MARK: Lage

    private func caretRect(_ i: Int) -> CGRect {
        let m = view.layoutManager, n = view.textStorage.length, inset = view.textContainerInset
        var r = CGRect(x: 0, y: 0, width: 2, height: ceil(font.lineHeight))
        if n > 0 {
            let newline = i == n && !single && (engine.text.character(at: n - 1) == 10)
            if newline, m.extraLineFragmentTextContainer != nil { r.origin = m.extraLineFragmentRect.origin }
            else {
                let g = m.glyphIndexForCharacter(at: min(i, n - 1)), line = m.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
                var x = m.location(forGlyphAt: g).x
                if i == n { x = m.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: view.textContainer).maxX }
                r = CGRect(x: line.minX + x, y: line.minY, width: 2, height: line.height)
            }
        }
        return r.offsetBy(dx: inset.left, dy: inset.top)
    }
    private func offset(at p: CGPoint) -> Int {
        let n = view.textStorage.length
        guard n > 0 else { return 0 }
        let m = view.layoutManager, inset = view.textContainerInset
        let q = CGPoint(x: p.x - view.frame.minX + view.contentOffset.x - inset.left, y: (single ? view.bounds.height / 2 : p.y - view.frame.minY + view.contentOffset.y) - inset.top)
        if m.extraLineFragmentTextContainer != nil, q.y >= m.extraLineFragmentRect.minY { return n }
        var f: CGFloat = 0
        let i = m.characterIndex(for: q, in: view.textContainer, fractionOfDistanceBetweenInsertionPoints: &f)
        if i < n, engine.text.character(at: i) == 10 { return i }
        return f > 0.5 ? min(n, NSMaxRange(engine.text.rangeOfComposedCharacterSequence(at: i))) : i
    }

    private func refresh() {
        hint.isHidden = engine.text.length > 0
        let s = engine.selection
        caret.isHidden = !isActive || s.length > 0
        caret.layer.removeAllAnimations()
        if !caret.isHidden {
            caret.frame = caretRect(engine.focus)
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [1, 1, 0, 0]; a.keyTimes = [0, 0.55, 0.6, 1]; a.duration = 1.1; a.repeatCount = .infinity
            caret.layer.add(a, forKey: "blink")
        }
        let path = UIBezierPath()
        if s.length > 0 {
            let m = view.layoutManager, inset = view.textContainerInset
            // Nur den sichtbaren Teil rechnen, sonst dauert "Alles markieren" in grossen Dateien lange
            let seen = m.glyphRange(forBoundingRect: CGRect(origin: view.contentOffset, size: view.bounds.size).insetBy(dx: 0, dy: -400), in: view.textContainer)
            let r = NSIntersectionRange(m.glyphRange(forCharacterRange: s, actualCharacterRange: nil), seen)
            if r.length > 0 {
                m.enumerateEnclosingRects(forGlyphRange: r, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: view.textContainer) { q, _ in
                    path.append(UIBezierPath(rect: q.offsetBy(dx: inset.left, dy: inset.top)))
                }
            }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        marks.fillColor = Theme.selection.resolvedColor(with: traitCollection).withAlphaComponent(isActive ? 0.35 : 0.15).cgColor
        marks.path = path.cgPath
        CATransaction.commit()
    }
    func reveal() {
        let r = caretRect(engine.focus).insetBy(dx: single ? -12 : 0, dy: single ? 0 : -6)
        let o = view.contentOffset, size = view.bounds.size
        var n = o
        if single { if r.maxX > o.x + size.width { n.x = r.maxX - size.width } else if r.minX < o.x { n.x = max(0, r.minX) } }
        else if r.maxY > o.y + size.height { n.y = r.maxY - size.height } else if r.minY < o.y { n.y = max(0, r.minY) }
        if n != o { view.contentOffset = n }
        refresh()
    }

    // MARK: Eingabe

    private func apply(_ edits: [TextEngine.Edit]) {
        guard !edits.isEmpty else { return }
        let t = view.textStorage
        t.beginEditing()
        for e in edits { t.replaceCharacters(in: e.range, with: NSAttributedString(string: shown(e.text), attributes: attributes)) }
        t.endEditing()
        goalX = nil
        reveal(); onChange?()
    }
    func insert(_ s: String, typing: Bool = true) { apply([engine.insert(s, isTyping: typing)].compactMap { $0 }) }
    func selectAll() { engine.selectAll(); refresh() }
    func select(_ r: NSRange) { engine.select(r.location, NSMaxRange(r)); reveal() }
    func undo() { apply(engine.undo()) }
    func redo() { apply(engine.redo()) }
    func copied() -> String? { engine.selection.length > 0 && !isSecure ? engine.selected : nil }
    func cut() -> String? { let s = copied(); if s != nil { apply([engine.insert("")].compactMap { $0 }) }; return s }

    func key(_ k: KeyStroke) -> Bool {
        let m = k.modifiers, word = m.contains(.option) || m.contains(.control), line = m.contains(.command), ext = m.contains(.shift)
        func move(_ x: TextEngine.Move) { engine.move(x, extend: ext); goalX = nil; reveal() }
        switch k.key {
        case "ArrowLeft": move(line ? .lineStart : word ? .wordLeft : .left)
        case "ArrowRight": move(line ? .lineEnd : word ? .wordRight : .right)
        case "ArrowUp", "ArrowDown":
            let up = k.key == "ArrowUp"
            if line || single { move(up ? .start : .end) } else { vertical(up ? -1 : 1, extend: ext) }
        case "PageUp", "PageDown": vertical((k.key == "PageUp" ? -1 : 1) * max(1, Int(view.bounds.height / font.lineHeight) - 2), extend: ext)
        case "Home": move(m.isDisjoint(with: [.command, .control]) ? .lineStart : .start)
        case "End": move(m.isDisjoint(with: [.command, .control]) ? .lineEnd : .end)
        case "Backspace": apply([engine.delete(line ? .lineStart : word ? .wordLeft : .left)].compactMap { $0 })
        case "Delete": apply([engine.delete(line ? .lineEnd : word ? .wordRight : .right)].compactMap { $0 })
        case "Enter": if single { onSubmit?() } else { insert("\n") }
        case "Tab":
            if single { return false }
            if engine.selection.length > 0 || ext { apply(engine.indent(out: ext)) } else { insert("\t") }
        default:
            if k.isShortcut("a") { selectAll() }
            else if k.isShortcut("z") { undo() }
            else if k.isShortcut("z", shift: true) || k.isShortcut("y") { redo() }
            else { return false }
        }
        return true
    }
    private func vertical(_ lines: Int, extend: Bool) {
        let r = caretRect(engine.focus), x = goalX ?? r.minX, y = r.midY + CGFloat(lines) * font.lineHeight
        let end = caretRect(engine.text.length)
        let to = y < view.textContainerInset.top ? 0 : y > end.maxY ? engine.text.length
            : offset(at: CGPoint(x: x - view.contentOffset.x + view.frame.minX, y: y - view.contentOffset.y + view.frame.minY))
        engine.select(extend ? engine.anchor : to, to)
        goalX = x; reveal()
    }

    func pointer(_ e: PointerEvent, at p: CGPoint) {
        guard e.button == .left else { return }
        switch e.phase {
        case .down:
            onFocusRequest?()
            let i = offset(at: p)
            goalX = nil
            if e.clicks == 2 { engine.selectWord(at: i) } else if e.clicks == 3 { single ? engine.selectAll() : engine.selectLine(at: i) }
            else { engine.select(e.modifiers.contains(.shift) ? engine.anchor : i, i); dragOrigin = engine.anchor }
            refresh()
        case .move:
            guard let dragOrigin else { return }
            if !single { if p.y < 0 { view.scrollBy(CGPoint(x: 0, y: p.y / 3)) } else if p.y > bounds.height { view.scrollBy(CGPoint(x: 0, y: (p.y - bounds.height) / 3)) } }
            engine.select(dragOrigin, offset(at: p)); refresh()
        case .up: dragOrigin = nil
        }
    }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor { .text }
    func wheel(_ d: CGPoint, at p: CGPoint, modifiers: Modifiers) -> Bool {
        guard !single else { return false }
        view.scrollBy(d); refresh()
        return true
    }
}
