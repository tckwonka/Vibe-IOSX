// VibeDesk, Apache-2.0.
import UIKit

/// Inhalt eines Fensters. Neue Programme (spaeter auch PureDarwin) leiten hiervon ab.
class DeskContent: UIView {
    weak var desktop: DesktopView?
    var windowID = UUID()
    var title = "" { didSet { if title != oldValue { desktop?.contentChanged(self) } } }
    /// Liegt in der Titelleiste, etwa die Tabs des Browsers.
    var titleAccessory: UIView? { nil }
    /// Zum Wiederherstellen nach einem Neustart.
    var payload: [String: String] { [:] }
    /// Eigene Menues in der Leiste oben.
    var menus: [(title: String, items: [MenuItem])] { [] }

    func focusChanged(_ isFront: Bool) {}
    /// true: Taste verbraucht
    func key(_ k: KeyStroke) -> Bool { false }
    func text(_ s: String) {}
    func copy(cut: Bool) {}
    func paste() {}
    /// Fragt bei ungesicherten Aenderungen nach und ruft dann `done`.
    func close(_ done: @escaping () -> Void) { done() }
    /// Wird nach dem Schliessen aufgerufen.
    func closed() {}
}

/// Rahmen mit Titelleiste. Lage und Reihenfolge verwaltet der Desktop.
final class WindowView: UIView, PointerTarget {
    let content: DeskContent, id: UUID
    private let clip = UIView(), bar = UIView(), label = UILabel(), line = UIView()
    private let closeButton, minimizeButton, zoomButton: DeskButton
    private weak var desktop: DesktopView?
    private var drag: (start: CGPoint, frame: CGRect, edges: Edges)?
    private var isMoving = false
    var isFullscreen = false { didSet { setNeedsLayout() } }

    init(id: UUID, content: DeskContent, desktop: DesktopView) {
        self.id = id; self.content = content; self.desktop = desktop
        closeButton = DeskButton(symbol: "xmark", name: "Fenster schließen", size: 10)
        minimizeButton = DeskButton(symbol: "minus", name: "Fenster ablegen", size: 10)
        zoomButton = DeskButton(symbol: "square", name: "Fenster maximieren", size: 10)
        super.init(frame: .zero)
        content.desktop = desktop; content.windowID = id
        backgroundColor = .clear; shadow(18, 0.32)
        clip.backgroundColor = Theme.window; clip.layer.cornerRadius = 10; clip.layer.cornerCurve = .continuous; clip.clipsToBounds = true
        clip.layer.borderWidth = 0.5; clip.layer.borderColor = UIColor(white: 0.5, alpha: 0.45).cgColor
        bar.backgroundColor = Theme.bar; line.backgroundColor = Theme.line
        label.font = Theme.font(13, .semibold); label.textAlignment = .center; label.lineBreakMode = .byTruncatingMiddle
        addSubview(clip)
        for v in [bar, content] { clip.addSubview(v) }
        for v in [line, label, zoomButton, minimizeButton, closeButton] { bar.addSubview(v) }
        if let a = content.titleAccessory { bar.addSubview(a); label.isHidden = true }
        closeButton.action = { [weak self] in self?.desktop?.requestClose(id) }
        minimizeButton.action = { [weak self] in self?.desktop?.minimize(id) }
        zoomButton.action = { [weak self] in self?.desktop?.toggleZoom(id) }
        zoomButton.secondary = { [weak self] _ in guard let self else { return }; self.desktop?.showMenu(self.desktop?.tileItems(id) ?? [], below: self.zoomButton) }
    }
    required init?(coder: NSCoder) { fatalError() }

    var isFront = false {
        didSet {
            label.textColor = isFront ? Theme.text : Theme.dim
            layer.shadowOpacity = isFront ? 0.4 : 0.2
            if isFront != oldValue { content.focusChanged(isFront) }
        }
    }
    func refreshTitle() { label.text = content.title; accessibilityLabel = content.title }

    override func layoutSubviews() {
        super.layoutSubviews()
        clip.frame = bounds
        clip.layer.cornerRadius = isFullscreen ? 0 : 10
        let h = isFullscreen ? 0 : WindowStack.titleBar, w = bounds.width
        bar.isHidden = isFullscreen
        bar.frame = CGRect(x: 0, y: 0, width: w, height: h)
        line.frame = CGRect(x: 0, y: h - 1, width: w, height: 1)
        closeButton.frame = CGRect(x: w - 34, y: 3, width: 28, height: 28)
        zoomButton.frame = CGRect(x: w - 64, y: 3, width: 28, height: 28)
        minimizeButton.frame = CGRect(x: w - 94, y: 3, width: 28, height: 28)
        label.frame = CGRect(x: 100, y: 0, width: max(0, w - 200), height: h)
        // Rechts bleibt immer ein Stueck Leiste zum Ziehen frei
        content.titleAccessory?.frame = CGRect(x: 6, y: 3, width: max(0, w - 150), height: 28)
        content.frame = CGRect(x: 0, y: h, width: w, height: bounds.height - h)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 10).cgPath
    }

    static func cursor(_ e: Edges) -> Cursor {
        if e == [.left, .top] || e == [.right, .bottom] { return .diagonalDown }
        if e == [.right, .top] || e == [.left, .bottom] { return .diagonalUp }
        return e.isEmpty ? .arrow : e.isDisjoint(with: [.left, .right]) ? .vertical : .horizontal
    }

    /// Kommt hier nur an, wenn kein Knopf und kein Inhalt getroffen wurde: Titelleiste oder Rand.
    func pointer(_ e: PointerEvent, at p: CGPoint) {
        guard let desktop, let superview else { return }
        let q = convert(p, to: superview)
        switch e.phase {
        case .down:
            guard e.button == .left else { return }
            let edges = isFullscreen ? [] : WindowStack.edges(at: q, of: frame)
            if edges.isEmpty, e.clicks == 2, p.y < WindowStack.titleBar { desktop.toggleZoom(id); return }
            guard !edges.isEmpty || p.y < WindowStack.titleBar else { return }
            drag = (q, frame, edges); isMoving = false
        case .move:
            guard let drag else { return }
            let d = CGPoint(x: q.x - drag.start.x, y: q.y - drag.start.y)
            if !isMoving, hypot(d.x, d.y) < 4 { return }
            if !isMoving, drag.edges.isEmpty, let free = desktop.untile(id) {
                // Aus der Kachel loesen: Das Fenster bleibt unter dem Zeiger
                let share = (drag.start.x - drag.frame.minX) / max(1, drag.frame.width)
                self.drag?.frame = CGRect(x: drag.start.x - free.width * share, y: drag.frame.minY, width: free.width, height: free.height)
            }
            isMoving = true
            desktop.drag(id, from: self.drag!.frame, by: d, edges: drag.edges, pointer: q)
        case .up:
            if isMoving, let drag { desktop.drop(id, moved: drag.edges.isEmpty, pointer: q) }
            drag = nil; isMoving = false
        }
    }
    func hover(_ p: CGPoint?, modifiers: Modifiers) -> Cursor {
        guard let p, let superview, !isFullscreen else { return .arrow }
        return Self.cursor(WindowStack.edges(at: convert(p, to: superview), of: frame))
    }
}
