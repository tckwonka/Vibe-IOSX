// VibeDesk, Apache-2.0.
import Foundation

enum Address {
    enum Engine: String, Codable, CaseIterable {
        case duckduckgo = "DuckDuckGo", google = "Google", ecosia = "Ecosia", startpage = "Startpage"
        var base: String {
            switch self {
            case .duckduckgo: return "https://duckduckgo.com/?q="
            case .google: return "https://www.google.com/search?q="
            case .ecosia: return "https://www.ecosia.org/search?q="
            case .startpage: return "https://www.startpage.com/do/search?q="
            }
        }
    }

    /// Macht aus einer Eingabe eine Adresse oder eine Suche.
    static func url(from input: String, engine: Engine) -> URL? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lower = s.lowercased()
        if ["http://", "https://", "about:"].contains(where: lower.hasPrefix), let u = URL(string: s) { return u }
        if !s.contains(" "), !s.contains("@") || s.contains("/") {
            let host = s.prefix { !"/?#".contains($0) }
            let name = host.split(separator: ":").first.map(String.init) ?? ""
            let labels = name.split(separator: ".", omittingEmptySubsequences: false)
            let isIP = labels.count == 4 && labels.allSatisfy { UInt8($0) != nil }
            let isLocal = name.lowercased() == "localhost" || name.lowercased().hasSuffix(".local")
            let isHost = labels.count > 1 && labels.allSatisfy { !$0.isEmpty } && labels.last!.count > 1 && labels.last!.allSatisfy(\.isLetter)
            if isIP || isLocal || isHost, let u = URL(string: (isIP || isLocal ? "http://" : "https://") + s) { return u }
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return URL(string: engine.base + (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""))
    }

    /// Kurze Form fuer die Adresszeile.
    static func display(_ url: URL?) -> String {
        guard let url, url.scheme != "about" else { return "" }
        if url.isFileURL { return url.lastPathComponent }
        var s = url.absoluteString
        if s.hasPrefix("https://") { s.removeFirst(8) }
        if s.hasSuffix("/"), s.filter({ $0 == "/" }).count == 1 { s.removeLast() }
        return s
    }
}

enum FileNames {
    /// "Bild.png" -> "Bild 2.png", wenn es den Namen schon gibt. Vorhandene Dateien werden nie ersetzt.
    static func free(_ name: String, exists: (String) -> Bool) -> String {
        let clean = sanitize(name)
        guard exists(clean) else { return clean }
        let ns = clean as NSString, ext = ns.pathExtension, base = ns.deletingPathExtension
        var n = 2
        while true {
            let candidate = "\(base) \(n)" + (ext.isEmpty ? "" : ".\(ext)")
            if !exists(candidate) { return candidate }
            n += 1
        }
    }

    static func sanitize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        while s.utf8.count > 200 { s.removeLast() }
        return s.isEmpty ? "Ohne Titel" : s
    }
}
