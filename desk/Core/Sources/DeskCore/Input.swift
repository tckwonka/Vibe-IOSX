// VibeDesk, Apache-2.0.
import Foundation

struct Modifiers: OptionSet, Equatable, Hashable {
    let rawValue: Int
    static let shift = Modifiers(rawValue: 1), control = Modifiers(rawValue: 2), option = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
}

/// Eine Steuertaste oder ein Tastenkuerzel. Normaler Text laeuft getrennt davon, weil iOS ihn zusammensetzt (Tottasten, Diktat).
struct KeyStroke: Equatable {
    /// Name wie im Web: "Enter", "ArrowLeft", "a"
    var key: String
    var code: String = ""
    var modifiers: Modifiers = []
    var isRepeat = false

    /// Befehlstaste, ersatzweise Strg fuer Tastaturen vom PC. AltGr meldet iOS als Wahltaste, nicht als Strg.
    var isCommand: Bool { !modifiers.isDisjoint(with: [.command, .control]) }
    func isShortcut(_ k: String, shift: Bool = false) -> Bool {
        isCommand && key.lowercased() == k && modifiers.contains(.shift) == shift
    }
}

enum PointerButton: Int { case left = 0, middle = 1, right = 2 }

struct PointerEvent {
    enum Phase: String { case move, down, up }
    var phase: Phase
    /// Punkt auf dem Desktop
    var location: CGPoint
    var button: PointerButton = .left
    var clicks = 1
    var modifiers: Modifiers = []
}

/// Zaehlt Doppel- und Dreifachklicks.
struct ClickCounter {
    private var last: (time: TimeInterval, point: CGPoint, button: PointerButton, count: Int)?

    mutating func press(_ button: PointerButton, at p: CGPoint, time: TimeInterval) -> Int {
        var n = 1
        if let l = last, l.button == button, time - l.time < 0.45, hypot(p.x - l.point.x, p.y - l.point.y) < 6 { n = l.count % 3 + 1 }
        last = (time, p, button, n)
        return n
    }
}

/// Zeigerbeschleunigung fuer das Trackpad: langsam genau, schnell weit.
enum Acceleration {
    static func apply(_ d: CGPoint, interval: TimeInterval, speed: Double) -> CGPoint {
        let v = hypot(d.x, d.y) / CGFloat(max(interval, 1.0 / 240)) // Punkte je Sekunde
        let gain = CGFloat(speed) * min(3.2, 0.75 + v / 550)
        return CGPoint(x: d.x * gain, y: d.y * gain)
    }
}
