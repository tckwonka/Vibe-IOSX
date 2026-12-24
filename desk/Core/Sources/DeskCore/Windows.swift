// VibeDesk, Apache-2.0.
import Foundation

/// Kanten, an denen ein Fenster gerade gezogen wird.
struct Edges: OptionSet, Equatable {
    let rawValue: Int
    static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), top = Edges(rawValue: 4), bottom = Edges(rawValue: 8)
}

/// Feste Plaetze, auf die ein Fenster springen kann.
enum Tile: String, Codable, CaseIterable {
    case full, left, right, topLeft, topRight, bottomLeft, bottomRight

    func frame(in area: CGRect) -> CGRect {
        let w = (area.width / 2).rounded(), h = (area.height / 2).rounded()
        let (x, y) = (area.minX, area.minY)
        switch self {
        case .full: return area
        case .left: return CGRect(x: x, y: y, width: w, height: area.height)
        case .right: return CGRect(x: x + w, y: y, width: area.width - w, height: area.height)
        case .topLeft: return CGRect(x: x, y: y, width: w, height: h)
        case .topRight: return CGRect(x: x + w, y: y, width: area.width - w, height: h)
        case .bottomLeft: return CGRect(x: x, y: y + h, width: w, height: area.height - h)
        case .bottomRight: return CGRect(x: x + w, y: y + h, width: area.width - w, height: area.height - h)
        }
    }

    /// Ziel beim Loslassen am Bildschirmrand, nil in der Mitte.
    static func target(at p: CGPoint, in screen: CGRect, margin: CGFloat = 6) -> Tile? {
        let left = p.x <= screen.minX + margin, right = p.x >= screen.maxX - margin
        let high = p.y < screen.minY + screen.height * 0.25, low = p.y > screen.maxY - screen.height * 0.25
        if left { return high ? .topLeft : low ? .bottomLeft : .left }
        if right { return high ? .topRight : low ? .bottomRight : .right }
        return p.y <= screen.minY + margin ? .full : nil
    }
}

/// Ein Fenster, wie es auch gespeichert wird.
struct WindowState: Codable, Equatable, Identifiable {
    var id = UUID()
    var app: String
    var frame: CGRect
    var tile: Tile?
    var minimized = false
    /// Schreibtisch, auf dem es liegt. nil in aelteren Sitzungen, gilt als der erste.
    var space: Int?
    /// Was das Programm zum Wiederherstellen braucht (Adressen, Dateipfad).
    var payload: [String: String] = [:]
}

/// Reihenfolge und Lage aller Fenster. Das letzte ist das vorderste.
struct WindowStack: Codable, Equatable {
    static let minimum = CGSize(width: 320, height: 200)
    static let titleBar: CGFloat = 34
    private(set) var windows: [WindowState] = []

    static let spaces = 4
    private var current: Int?
    /// Der gezeigte Schreibtisch, ab 0.
    var space: Int { get { current ?? 0 } set { current = min(max(0, newValue), Self.spaces - 1) } }
    func isHere(_ w: WindowState) -> Bool { (w.space ?? 0) == space }
    func isVisible(_ w: WindowState) -> Bool { !w.minimized && isHere(w) }

    var front: WindowState? { windows.last(where: isVisible) }
    /// Nimmt das Fenster mit auf einen anderen Schreibtisch.
    mutating func move(_ id: UUID, to s: Int) { space = s; let n = space; update(id) { $0.space = n }; raise(id) }
    subscript(id: UUID) -> WindowState? { windows.first { $0.id == id } }

    mutating func update(_ id: UUID, _ change: (inout WindowState) -> Void) {
        if let i = windows.firstIndex(where: { $0.id == id }) { change(&windows[i]) }
    }

    @discardableResult
    mutating func open(_ app: String, size: CGSize, in area: CGRect, payload: [String: String] = [:]) -> WindowState {
        let w = min(size.width, area.width), h = min(size.height, area.height)
        var origin = CGPoint(x: area.minX + ((area.width - w) / 2).rounded(), y: area.minY + ((area.height - h) / 3).rounded())
        // Versetzt oeffnen, solange dort schon eines liegt
        while windows.contains(where: { isVisible($0) && abs($0.frame.minX - origin.x) < 4 && abs($0.frame.minY - origin.y) < 4 }) {
            origin.x += 28; origin.y += 28
            if origin.x + w > area.maxX || origin.y + h > area.maxY {
                origin = CGPoint(x: area.minX + CGFloat(windows.count % 7) * 11, y: area.minY + CGFloat(windows.count % 5) * 9)
                break
            }
        }
        let state = WindowState(app: app, frame: CGRect(origin: origin, size: CGSize(width: w, height: h)), space: space, payload: payload)
        windows.append(state)
        return state
    }

    mutating func close(_ id: UUID) { windows.removeAll { $0.id == id } }

    mutating func raise(_ id: UUID) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        var w = windows.remove(at: i)
        w.minimized = false
        windows.append(w)
        space = w.space ?? 0
    }

    mutating func minimize(_ id: UUID) { update(id) { $0.minimized = true } }

    mutating func setTile(_ id: UUID, _ tile: Tile?) { update(id) { $0.tile = tile } }

    /// Sichtbare Lage: Kachel oder freies Fenster.
    func frame(of id: UUID, in area: CGRect) -> CGRect {
        guard let w = self[id] else { return .zero }
        return w.tile?.frame(in: area) ?? w.frame
    }

    /// Holt freie Fenster zurueck in die Flaeche, etwa nach dem Wechsel zwischen Monitor und iPhone.
    static func fit(_ f: CGRect, in area: CGRect) -> CGRect {
        let w = min(max(f.width, min(minimum.width, area.width)), area.width), h = min(max(f.height, min(minimum.height, area.height)), area.height)
        return CGRect(x: min(max(f.minX, area.minX), area.maxX - w), y: min(max(f.minY, area.minY), area.maxY - h), width: w, height: h)
    }

    /// Verschieben: Die Titelleiste bleibt immer greifbar.
    static func move(_ f: CGRect, by d: CGPoint, in area: CGRect) -> CGRect {
        let keep: CGFloat = 80
        return CGRect(x: min(max(f.minX + d.x, area.minX + keep - f.width), area.maxX - keep),
                      y: min(max(f.minY + d.y, area.minY), area.maxY - titleBar), width: f.width, height: f.height)
    }

    static func resize(_ f: CGRect, _ edges: Edges, by d: CGPoint, in area: CGRect, minimum: CGSize = minimum) -> CGRect {
        var (l, r, t, b) = (f.minX, f.maxX, f.minY, f.maxY)
        if edges.contains(.left) { l = min(max(l + d.x, area.minX), r - minimum.width) }
        if edges.contains(.right) { r = max(min(r + d.x, area.maxX), l + minimum.width) }
        if edges.contains(.top) { t = min(max(t + d.y, area.minY), b - minimum.height) }
        if edges.contains(.bottom) { b = max(min(b + d.y, area.maxY), t + minimum.height) }
        return CGRect(x: l, y: t, width: r - l, height: b - t)
    }

    static func edges(at p: CGPoint, of f: CGRect, grip: CGFloat = 5) -> Edges {
        guard f.insetBy(dx: -grip, dy: -grip).contains(p) else { return [] }
        var e: Edges = []
        let corner: CGFloat = 14
        if p.x <= f.minX + 1 { e.insert(.left) } else if p.x >= f.maxX - 1 { e.insert(.right) }
        if p.y <= f.minY + 1 { e.insert(.top) } else if p.y >= f.maxY - 1 { e.insert(.bottom) }
        if !e.isDisjoint(with: [.top, .bottom]) {
            if p.x < f.minX + corner { e.insert(.left) } else if p.x > f.maxX - corner { e.insert(.right) }
        }
        if !e.isDisjoint(with: [.left, .right]) {
            if p.y < f.minY + corner { e.insert(.top) } else if p.y > f.maxY - corner { e.insert(.bottom) }
        }
        return e
    }
}
