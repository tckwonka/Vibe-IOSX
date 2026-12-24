// VibeDesk, Apache-2.0.
import Foundation

/// Rechnet Eingaben wie "3,5 * (2 + 4)^2" oder "200 + 19%" aus.
struct Calculator {
    private var s: [Character], i = 0

    static func evaluate(_ input: String) -> Double? {
        var c = Calculator(s: Array(input.filter { !$0.isWhitespace }))
        guard !c.s.isEmpty, let v = c.sum(), c.i == c.s.count, v.isFinite else { return nil }
        return v
    }
    /// Nur wenn wirklich gerechnet wird, nicht bei einer blossen Zahl.
    static func looksLikeMath(_ s: String) -> Bool { s.contains(where: \.isNumber) && s.dropFirst().contains { "+-*/^%×÷−:(".contains($0) } && !s.contains("//") }

    static func format(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE"); f.numberStyle = abs(v) >= 1e15 || (v != 0 && abs(v) < 1e-9) ? .scientific : .decimal
        f.maximumSignificantDigits = 14; f.usesSignificantDigits = true; f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    private init(s: [Character]) { self.s = s }
    private var next: Character? { i < s.count ? s[i] : nil }
    private mutating func take(_ options: String) -> Character? {
        guard let c = next, options.contains(c) else { return nil }
        i += 1
        return c
    }
    private mutating func sum() -> Double? {
        guard var v = product() else { return nil }
        while let op = take("+-−") {
            let start = i
            guard let r = product() else { return nil }
            // "200 + 19%" meint 19 Prozent von 200
            let percent = i > start && s[i - 1] == "%" && !s[start..<i].contains { "*/×÷:".contains($0) }
            let x = percent ? v * r : r
            v = op == "+" ? v + x : v - x
        }
        return v
    }
    private mutating func product() -> Double? {
        guard var v = unary() else { return nil }
        while let op = take("*/×÷:·") {
            guard let r = unary() else { return nil }
            if "*×·".contains(op) { v *= r } else { v /= r }
        }
        return v
    }
    private mutating func unary() -> Double? {
        if take("-−") != nil { return unary().map { -$0 } }
        if take("+") != nil { return unary() }
        return power()
    }
    private mutating func power() -> Double? {
        guard var v = atom() else { return nil }
        while take("%") != nil { v /= 100 }
        if take("^") != nil { guard let e = unary() else { return nil }; v = pow(v, e) }
        return v
    }
    private mutating func atom() -> Double? {
        if take("(") != nil {
            guard let v = sum(), take(")") != nil else { return nil }
            return v
        }
        if take("√") != nil { return atom().map { $0.squareRoot() } }
        if take("π") != nil { return .pi }
        var t = ""
        while let c = next, c.isASCII && c.isNumber || c == "," || c == "." { t.append(c); i += 1 }
        // Deutsch: Komma trennt, Punkte gliedern Tausender. Ein einzelner Punkt ohne Komma ist auch ein Komma.
        if t.contains(",") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        else if t.filter({ $0 == "." }).count > 1 { t = t.replacingOccurrences(of: ".", with: "") }
        return t.isEmpty ? nil : Double(t)
    }
}

/// Sucht nach Wortanfaengen und Teilstuecken. Groesser ist besser, nil passt nicht.
enum Match {
    static func score(_ query: String, _ text: String) -> Int? {
        let q = fold(query), t = fold(text)
        guard !q.isEmpty else { return 0 }
        if t == q { return 100 }
        if t.hasPrefix(q) { return 80 }
        let words = t.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(q) }) { return 60 }
        if t.contains(q) { return 40 }
        let parts = q.split(separator: " ")
        return parts.count > 1 && parts.allSatisfy { p in words.contains { $0.hasPrefix(p) } } ? 50 : nil
    }
    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).lowercased() }
}
