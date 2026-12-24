// VibeDesk, Apache-2.0.
import UIKit

/// Unsichtbares Textfeld auf dem iPhone, das alle Tasten annimmt.
///
/// Text setzt iOS selbst zusammen (deutsche Tottasten, Emoji, Diktat). Steuertasten und Kuerzel fangen wir vorher ab.
final class KeySink: UITextView, UITextViewDelegate {
    var onKey: ((KeyStroke) -> Void)?
    var onText: ((String) -> Void)?
    private var repeatTimer: Timer?, repeating: UIKeyboardHIDUsage?
    private let noKeyboard = UIView()
    /// Ohne Bildschirmtastatur bleibt das Feld aktiv und nimmt weiter echte Tasten an.
    var showsKeyboard = false { didSet { inputView = showsKeyboard ? nil : noKeyboard; reloadInputViews() } }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 1, height: 1), textContainer: nil)
        inputView = noKeyboard
        delegate = self; alpha = 0.011; tintColor = .clear; textColor = .clear; backgroundColor = .clear
        autocorrectionType = .no; autocapitalizationType = .none; spellCheckingType = .no
        smartQuotesType = .no; smartDashesType = .no; smartInsertDeleteType = .no
        inputAssistantItem.leadingBarButtonGroups = []; inputAssistantItem.trailingBarButtonGroups = []
        accessibilityIdentifier = "Tasten"
        reset()
    }
    required init?(coder: NSCoder) { fatalError() }

    // Ein Zeichen Vorrat, sonst meldet die Bildschirmtastatur die Loeschtaste nicht
    private func reset() { text = "\u{200B}"; selectedRange = NSRange(location: 1, length: 0) }
    func textViewDidChange(_ t: UITextView) {
        guard markedTextRange == nil else { return } // eine Tottaste wartet noch auf den Buchstaben
        let s = text.replacingOccurrences(of: "\u{200B}", with: "")
        reset()
        guard !s.isEmpty else { return }
        if s == "\n" { onKey?(KeyStroke(key: "Enter", code: "Enter")) } else if s == "\t" { onKey?(KeyStroke(key: "Tab", code: "Tab")) } else { onText?(s) }
    }
    override func deleteBackward() {
        if markedTextRange != nil { super.deleteBackward() } else { onKey?(KeyStroke(key: "Backspace", code: "Backspace")) }
    }
    override func canPerformAction(_ a: Selector, withSender s: Any?) -> Bool { false }

    private static let names: [UIKeyboardHIDUsage: String] = [
        .keyboardReturnOrEnter: "Enter", .keypadEnter: "Enter", .keyboardEscape: "Escape", .keyboardDeleteOrBackspace: "Backspace", .keyboardTab: "Tab", .keyboardDeleteForward: "Delete",
        .keyboardLeftArrow: "ArrowLeft", .keyboardRightArrow: "ArrowRight", .keyboardUpArrow: "ArrowUp", .keyboardDownArrow: "ArrowDown", .keyboardHome: "Home", .keyboardEnd: "End",
        .keyboardPageUp: "PageUp", .keyboardPageDown: "PageDown", .keyboardF1: "F1", .keyboardF2: "F2", .keyboardF3: "F3", .keyboardF4: "F4", .keyboardF5: "F5", .keyboardF6: "F6",
        .keyboardF7: "F7", .keyboardF8: "F8", .keyboardF9: "F9", .keyboardF10: "F10", .keyboardF11: "F11", .keyboardF12: "F12",
    ]
    private static func code(_ k: UIKeyboardHIDUsage) -> String {
        let r = k.rawValue
        if r >= 4, r <= 29 { return "Key" + String(UnicodeScalar(UInt8(65 + r - 4))) }
        if r >= 30, r <= 39 { return "Digit\((r - 29) % 10)" }
        return k == .keyboardSpacebar ? "Space" : names[k] ?? ""
    }
    private func modifiers(_ f: UIKeyModifierFlags) -> Modifiers {
        var m: Modifiers = []
        if f.contains(.shift) { m.insert(.shift) }; if f.contains(.control) { m.insert(.control) }
        if f.contains(.alternate) { m.insert(.option) }; if f.contains(.command) { m.insert(.command) }
        return m
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for p in presses {
            guard let k = p.key else { rest.insert(p); continue }
            let m = modifiers(k.modifierFlags)
            Desk.shared.modifiers = m
            let name = Self.names[k.keyCode], isShortcut = !m.isDisjoint(with: [.command, .control])
            if name == nil, !isShortcut, !(m == .option && (k.keyCode == .keyboardW || k.keyCode == .keyboardSpacebar)) {
                Desk.shared.lastKey = (k.characters, Self.code(k.keyCode)); rest.insert(p); continue
            }
            if markedTextRange != nil { rest.insert(p); continue }
            let ch = k.charactersIgnoringModifiers
            guard name != nil || (!ch.isEmpty && ch.first!.isASCII || ch.count == 1) else { rest.insert(p); continue }
            var s = KeyStroke(key: name ?? ch, code: Self.code(k.keyCode), modifiers: m)
            onKey?(s)
            repeatTimer?.invalidate(); repeating = k.keyCode; s.isRepeat = true
            guard name.map({ $0.hasPrefix("Arrow") || ["Backspace", "Delete", "PageUp", "PageDown"].contains($0) }) ?? false else { continue }
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { [weak self] _ in self?.onKey?(s) }
            }
        }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }
    private func ended(_ presses: Set<UIPress>) {
        for p in presses { if let k = p.key { Desk.shared.modifiers = modifiers(k.modifierFlags); if k.keyCode == repeating { repeatTimer?.invalidate(); repeating = nil } } }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { ended(presses); super.pressesEnded(presses, with: event) }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { repeatTimer?.invalidate(); Desk.shared.modifiers = []; super.pressesCancelled(presses, with: event) }
    override func resignFirstResponder() -> Bool { repeatTimer?.invalidate(); Desk.shared.modifiers = []; return super.resignFirstResponder() }
}
