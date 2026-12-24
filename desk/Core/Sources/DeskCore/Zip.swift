// VibeDesk, Apache-2.0.
import Foundation

/// Liest das Inhaltsverzeichnis eines ZIP-Archivs. Entpacken der Daten uebernimmt die App mit Apples Compression.
struct ZipArchive {
    struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
    struct Entry: Equatable { var path: [String]; var isFolder: Bool; var method: Int; var packed: Int; var size: Int; var crc: UInt32; var offset: Int }
    let data: Data
    private(set) var entries: [Entry] = []

    init(_ d: Data) throws {
        data = d
        func bad(_ s: String = "Das Archiv ist beschädigt.") -> Failure { Failure(s) }
        // Das Ende des Verzeichnisses steht ganz hinten, davor hoechstens 64 KB Kommentar
        guard d.count >= 22 else { throw bad() }
        var end = d.count - 22
        while Self.u32(d, end) != 0x06054b50 { end -= 1; if end < 0 || end < d.count - 65_557 { throw bad() } }
        let count = Self.u16(d, end + 10)
        var p = Self.u32(d, end + 16)
        guard count != 0xffff, p != 0xffffffff else { throw bad("Archive über 4 GB gehen noch nicht.") }
        for _ in 0..<count {
            guard p + 46 <= end, Self.u32(d, p) == 0x02014b50 else { throw bad() }
            let flags = Self.u16(d, p + 8), n = Self.u16(d, p + 28), next = p + 46 + n + Self.u16(d, p + 30) + Self.u16(d, p + 32)
            guard next <= end else { throw bad() }
            guard flags & 1 == 0 else { throw bad("Das Archiv ist mit einem Passwort geschützt.") }
            let raw = d.subdata(in: d.startIndex + p + 46..<d.startIndex + p + 46 + n)
            let name = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? "Datei"
            // Pfade duerfen den Zielordner nicht verlassen
            let path = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").map(String.init).filter { $0 != "." }
            guard !path.contains("..") else { throw bad("Das Archiv enthält unsichere Pfade.") }
            if !path.isEmpty, path[0] != "__MACOSX", path.last != ".DS_Store" {
                entries.append(Entry(path: path, isFolder: name.hasSuffix("/"), method: Self.u16(d, p + 10), packed: Self.u32(d, p + 20), size: Self.u32(d, p + 24), crc: UInt32(Self.u32(d, p + 16)), offset: Self.u32(d, p + 42)))
            }
            p = next
        }
    }
    var totalSize: Int { entries.reduce(0) { $0 + $1.size } }

    /// Die gepackten Bytes eines Eintrags.
    func packed(_ e: Entry) throws -> Data {
        guard e.offset + 30 <= data.count, Self.u32(data, e.offset) == 0x04034b50 else { throw Failure("Das Archiv ist beschädigt.") }
        let from = e.offset + 30 + Self.u16(data, e.offset + 26) + Self.u16(data, e.offset + 28)
        guard from + e.packed <= data.count else { throw Failure("Das Archiv ist unvollständig.") }
        return data.subdata(in: data.startIndex + from..<data.startIndex + from + e.packed)
    }
    private static func u16(_ d: Data, _ i: Int) -> Int { Int(d[d.startIndex + i]) | Int(d[d.startIndex + i + 1]) << 8 }
    private static func u32(_ d: Data, _ i: Int) -> Int { u16(d, i) | u16(d, i + 2) << 16 }

    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
}
