// VibeDesk, Apache-2.0.
import UIKit

enum Theme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor { t in
            let c = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: alpha)
        }
    }
    static let accent = dynamic(0x0E7C7B, 0x2BB3A8)
    static let window = dynamic(0xFBFAF8, 0x1F2226)
    static let bar = dynamic(0xEEEBE6, 0x2A2E33)
    static let field = dynamic(0xFFFFFF, 0x16181B)
    static let line = dynamic(0xD8D3CB, 0x3A3F45)
    static let text = dynamic(0x1E2226, 0xECEDEE)
    static let dim = dynamic(0x6B6F73, 0x9AA0A6)
    static let hover = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.09) : UIColor(white: 0, alpha: 0.07) }
    static let selection = dynamic(0x0E7C7B, 0x2BB3A8, alpha: 0.3)
    static let danger = dynamic(0xC0392B, 0xE5675A)

    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }

    static let wallpapers: [(name: String, colors: [UInt32])] = [
        ("Fjord", [0x0B3C49, 0x197278, 0xE0A458]), ("Abend", [0x2B1B3D, 0x8E3B46, 0xF2A65A]),
        ("Wald", [0x10261C, 0x2F5D46, 0xA3B565]), ("Schiefer", [0x22262B, 0x3A424B, 0x66717D]),
    ]
}

extension UIColor {
    convenience init(rgb c: UInt32) {
        self.init(red: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)
    }
}

/// Einstellungen, die einen Neustart ueberleben.
enum Prefs {
    private static let d = UserDefaults.standard
    static var engine: Address.Engine {
        get { Address.Engine(rawValue: d.string(forKey: "engine") ?? "") ?? .duckduckgo }
        set { d.set(newValue.rawValue, forKey: "engine") }
    }
    static var speed: Double { get { d.object(forKey: "speed") as? Double ?? 1.4 } set { d.set(newValue, forKey: "speed") } }
    static var naturalScroll: Bool { get { d.object(forKey: "natural") as? Bool ?? true } set { d.set(newValue, forKey: "natural") } }
    static var scale: Double { get { d.object(forKey: "scale") as? Double ?? 1 } set { d.set(newValue, forKey: "scale") } }
    static var wallpaper: Int { get { min(max(0, d.integer(forKey: "wallpaper")), Theme.wallpapers.count - 1) } set { d.set(newValue, forKey: "wallpaper") } }
    /// 0 wie das iPhone, 1 hell, 2 dunkel
    static var style: Int { get { d.integer(forKey: "style") } set { d.set(newValue, forKey: "style") } }
    static var bookmarks: [[String]] { get { d.array(forKey: "bookmarks") as? [[String]] ?? [] } set { d.set(newValue, forKey: "bookmarks") } }
    /// Besuchte Seiten, neueste zuerst: Adresse, Titel
    static var history: [[String]] { get { (d.array(forKey: "history") as? [[String]] ?? []).filter { $0.count == 2 } } set { d.set(Array(newValue.prefix(400)), forKey: "history") } }
    /// Webseiten im Dock: Adresse, Name
    static var webApps: [[String]] { get { (d.array(forKey: "webApps") as? [[String]] ?? []).filter { $0.count == 2 } } set { d.set(newValue, forKey: "webApps") } }
    static var blocksAds: Bool { get { d.object(forKey: "blocksAds") as? Bool ?? true } set { d.set(newValue, forKey: "blocksAds") } }
    static var folders: [Data] { get { d.array(forKey: "folders") as? [Data] ?? [] } set { d.set(newValue, forKey: "folders") } }
}
