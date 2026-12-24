// VibeDesk, Apache-2.0.
import Foundation

/// Textbearbeitung ohne UIKit: Text, Markierung, Rueckgaengig. Die Ansicht zeichnet nur.
///
/// iOS gibt einem Textfeld auf dem Monitor keinen Tastaturfokus. Deshalb liegt die ganze Logik hier.
/// Alle Positionen zaehlen UTF-16 wie NSString.
struct TextEngine {
    struct Edit { var range: NSRange; var text: String }
    enum Move { case left, right, wordLeft, wordRight, lineStart, lineEnd, start, end }

    private(set) var text: NSMutableString
    private(set) var anchor = 0
    private(set) var focus = 0
    private var undos: [(edit: Edit, anchor: Int, focus: Int, group: Int)] = []
    private var redos: [(edit: Edit, anchor: Int, focus: Int, group: Int)] = []
    private var group = 0
    private var typing: Int?
    var singleLine = false

    init(_ s: String = "") { text = NSMutableString(string: s) }

    var string: String { text as String }
    var selection: NSRange { NSRange(location: min(anchor, focus), length: abs(anchor - focus)) }
    var selected: String { text.substring(with: selection) }
    var canUndo: Bool { !undos.isEmpty }
    var canRedo: Bool { !redos.isEmpty }

    // MARK: Markierung

    mutating func select(_ a: Int, _ f: Int) {
        anchor = clamp(a); focus = clamp(f); typing = nil
    }
    mutating func selectAll() { select(0, text.length) }
    mutating func selectWord(at i: Int) { let r = word(at: clamp(i)); select(r.location, NSMaxRange(r)) }
    mutating func selectLine(at i: Int) { let r = text.lineRange(for: NSRange(location: clamp(i), length: 0)); select(r.location, NSMaxRange(r)) }

    mutating func move(_ m: Move, extend: Bool) {
        let r = selection
        if !extend, r.length > 0, m == .left || m == .right {
            select(m == .left ? r.location : NSMaxRange(r), m == .left ? r.location : NSMaxRange(r))
            return
        }
        let to = target(m)
        select(extend ? anchor : to, to)
    }

    private func target(_ m: Move) -> Int {
        switch m {
        case .left: return focus == 0 ? 0 : text.rangeOfComposedCharacterSequence(at: focus - 1).location
        case .right: return focus >= text.length ? text.length : NSMaxRange(text.rangeOfComposedCharacterSequence(at: focus))
        case .start: return 0
        case .end: return text.length
        case .lineStart: return text.lineRange(for: NSRange(location: focus, length: 0)).location
        case .lineEnd:
            var end = 0
            text.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: focus, length: 0))
            return end
        case .wordRight:
            var i = focus
            while i < text.length, !isWord(i) { i += 1 }
            while i < text.length, isWord(i) { i += 1 }
            return i
        case .wordLeft:
            var i = focus
            while i > 0, !isWord(i - 1) { i -= 1 }
            while i > 0, isWord(i - 1) { i -= 1 }
            return i
        }
    }

    private static let wordSet = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
    private func isWord(_ i: Int) -> Bool {
        let c = text.character(at: i)
        guard let u = UnicodeScalar(c) else { return true } // Teil eines Ersatzpaars, nie dazwischen anhalten
        return Self.wordSet.contains(u)
    }
    private func word(at i: Int) -> NSRange {
        guard text.length > 0 else { return NSRange(location: 0, length: 0) }
        var a = i, b = i
        while a > 0, isWord(a - 1) { a -= 1 }
        while b < text.length, isWord(b) { b += 1 }
        return a == b ? (i < text.length ? text.rangeOfComposedCharacterSequence(at: i) : NSRange(location: i, length: 0)) : NSRange(location: a, length: b - a)
    }
    /// Nie ausserhalb und nie mitten in einem zusammengesetzten Zeichen.
    private func clamp(_ i: Int) -> Int {
        guard i > 0, i < text.length else { return min(max(0, i), text.length) }
        return text.rangeOfComposedCharacterSequence(at: i).location
    }

    // MARK: Aendern

    /// Ersetzt die Markierung. Liefert die Aenderung fuer die Ansicht.
    @discardableResult
    mutating func insert(_ s: String, isTyping: Bool = false) -> Edit? {
        var s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if singleLine { s = s.replacingOccurrences(of: "\n", with: " ") }
        guard !s.isEmpty || selection.length > 0 else { return nil }
        // Zusammenhaengendes Tippen ist ein Schritt, ein Zeilenumbruch oder Leerzeichen beginnt den naechsten
        let joins = isTyping && typing == focus && selection.length == 0 && s != "\n"
        return replace(selection, with: s, joins: joins, typing: isTyping && s != "\n" && s != " ")
    }

    mutating func delete(_ m: Move) -> Edit? {
        if selection.length == 0 {
            let to = target(m)
            guard to != focus else { return nil }
            let r = NSRange(location: min(to, focus), length: abs(to - focus))
            return replace(r, with: "", joins: false, typing: false)
        }
        return replace(selection, with: "", joins: false, typing: false)
    }

    /// Rueckt die markierten Zeilen ein oder aus. Mehrere Zeilen sind ein gemeinsamer Schritt.
    mutating func indent(out: Bool) -> [Edit] {
        let lines = text.lineRange(for: selection)
        var starts: [Int] = [], i = lines.location
        repeat {
            starts.append(i)
            i = NSMaxRange(text.lineRange(for: NSRange(location: i, length: 0)))
        } while i < NSMaxRange(lines)
        var edits: [Edit] = [], (a, f) = (anchor, focus)
        var first = true
        for s in starts.reversed() {
            var length = 0
            if out {
                if s < text.length, text.character(at: s) == 9 { length = 1 }
                else { while length < 4, s + length < text.length, text.character(at: s + length) == 32 { length += 1 } }
                if length == 0 { continue }
            }
            edits.append(replace(NSRange(location: s, length: length), with: out ? "" : "\t", joins: !first, typing: false))
            first = false
            let shift = out ? -length : 1
            if a >= s { a = max(s, a + shift) }
            if f >= s { f = max(s, f + shift) }
        }
        select(a, f)
        return edits
    }

    private mutating func replace(_ r: NSRange, with s: String, joins: Bool, typing isTyping: Bool) -> Edit {
        if !joins { group += 1 }
        let old = text.substring(with: r), length = (s as NSString).length
        undos.append((Edit(range: NSRange(location: r.location, length: length), text: old), anchor, focus, group))
        if undos.count > 5000 { undos.removeFirst(1000) }
        redos.removeAll()
        text.replaceCharacters(in: r, with: s)
        anchor = r.location + length; focus = anchor
        typing = isTyping ? focus : nil
        return Edit(range: r, text: s)
    }

    mutating func undo() -> [Edit] { step(from: \.undos, to: \.redos) }
    mutating func redo() -> [Edit] { step(from: \.redos, to: \.undos) }

    private typealias Entry = (edit: Edit, anchor: Int, focus: Int, group: Int)
    private mutating func step(from: WritableKeyPath<TextEngine, [Entry]>, to: WritableKeyPath<TextEngine, [Entry]>) -> [Edit] {
        guard let g = self[keyPath: from].last?.group else { return [] }
        var out: [Edit] = []
        typing = nil
        while let e = self[keyPath: from].last, e.group == g {
            self[keyPath: from].removeLast()
            let inverse = Edit(range: NSRange(location: e.edit.range.location, length: (e.edit.text as NSString).length), text: text.substring(with: e.edit.range))
            self[keyPath: to].append((inverse, anchor, focus, g))
            text.replaceCharacters(in: e.edit.range, with: e.edit.text)
            out.append(e.edit)
            anchor = clamp(e.anchor); focus = clamp(e.focus)
        }
        return out
    }

    // MARK: Suchen

    func find(_ s: String, from: Int, backwards: Bool = false) -> NSRange? {
        guard !s.isEmpty else { return nil }
        let o: NSString.CompareOptions = backwards ? [.caseInsensitive, .backwards] : [.caseInsensitive]
        let first = backwards ? NSRange(location: 0, length: clamp(from)) : NSRange(location: clamp(from), length: text.length - clamp(from))
        var r = text.range(of: s, options: o, range: first)
        if r.location == NSNotFound { r = text.range(of: s, options: o) } // am Ende von vorn weiter
        return r.location == NSNotFound ? nil : r
    }
}
