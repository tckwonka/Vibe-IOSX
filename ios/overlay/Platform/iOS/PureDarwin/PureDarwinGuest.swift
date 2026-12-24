// PureDarwin Phone, Apache-2.0. Ergaenzung zu UTM, siehe NOTICE.
import CryptoKit
import Foundation

/// Ein geprueftes Gast-Image. Die Liste liegt als guest-profiles.json in der App.
struct PureDarwinProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var version: String
    /// Dateiname, unter dem das Image ausgeliefert wird.
    var fileName: String
    var sha256: String
    var size: Int64
    /// Leeres Sitzungs-Overlay und Konfiguration in den Ressourcen der App.
    var sessionTemplate: String
    var configTemplate: String
}

enum PureDarwinError: LocalizedError, Equatable {
    case wrongSize(expected: Int64, actual: Int64)
    case checksumMismatch
    case unknownImage
    case notEnoughSpace(needed: Int64, available: Int64)
    case alreadyInstalled
    case notInstalled
    case missingResource(String)

    var errorDescription: String? {
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        switch self {
        case .wrongSize(let expected, let actual):
            return "Die Datei ist unvollständig oder falsch: \(size(actual)) statt \(size(expected)). Bitte kopiere sie noch einmal auf das iPhone."
        case .checksumMismatch:
            return "Die Prüfsumme stimmt nicht. Die Datei ist beschädigt. Bitte kopiere sie noch einmal auf das iPhone."
        case .unknownImage:
            return "Dieses Image gehört zu keiner Version, die diese App kennt."
        case .notEnoughSpace(let needed, let available):
            return "Zu wenig freier Speicher: \(size(needed)) nötig, \(size(available)) frei."
        case .alreadyInstalled:
            return "PureDarwin ist schon eingerichtet. Deine Daten bleiben unverändert."
        case .notInstalled:
            return "PureDarwin ist noch nicht eingerichtet."
        case .missingResource(let name):
            return "In der App fehlt die Datei \(name)."
        }
    }
}

/// Legt die VM an: Basisimage (nur lesbar), Sitzung (Overlay) und UEFI-Variablen sind getrennte Dateien.
///
/// Alles entsteht in einem Zwischenordner und wird erst nach bestandener Pruefung an seinen Platz
/// verschoben. Ein Abbruch oder Fehler laesst vorhandene Daten unberuehrt.
struct PureDarwinInstaller {
    static let bundleName = "PureDarwin.utm"
    static let baseName = "puredarwin-base.qcow2"
    static let sessionName = "puredarwin-session.qcow2"
    static let efiName = "efi_vars.fd"
    /// Bleibt nach dem Import fuer die wachsende Sitzung frei.
    static let reserve: Int64 = 2 << 30

    let documents: URL
    let resources: URL
    var availableSpace: () -> Int64?

    init(documents: URL, resources: URL, availableSpace: (() -> Int64?)? = nil) {
        self.documents = documents
        self.resources = resources
        self.availableSpace = availableSpace ?? {
            try? documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        }
    }

    var vmURL: URL { documents.appendingPathComponent(Self.bundleName, isDirectory: true) }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: vmURL.path) }

    static func profiles(in resources: URL) throws -> [PureDarwinProfile] {
        try JSONDecoder().decode([PureDarwinProfile].self, from: Data(contentsOf: resources.appendingPathComponent("PureDarwinData/guest-profiles.json")))
    }

    /// Ein Image, das schon per Dateien-App oder Kabel im Ordner der App liegt.
    func findSource(profiles: [PureDarwinProfile]) -> URL? {
        profiles.map { documents.appendingPathComponent($0.fileName) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func resource(_ name: String) throws -> URL {
        let url = resources.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PureDarwinError.missingResource(name)
        }
        return url
    }

    /// Kopiert und prueft in einem Durchgang.
    func install(from source: URL, profiles: [PureDarwinProfile], progress: @escaping (Double) -> Void = { _ in }) throws {
        let fm = FileManager.default
        guard !isInstalled else {
            throw PureDarwinError.alreadyInstalled
        }
        let actual = Int64(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let sameName = profiles.first { $0.fileName == source.lastPathComponent }
        guard profiles.contains(where: { $0.size == actual }) else {
            throw sameName.map { PureDarwinError.wrongSize(expected: $0.size, actual: actual) } ?? .unknownImage
        }
        let needed = actual + Self.reserve
        if let available = availableSpace(), available < needed {
            throw PureDarwinError.notEnoughSpace(needed: needed, available: available)
        }

        let staging = documents.appendingPathComponent(".puredarwin-import", isDirectory: true)
        try? fm.removeItem(at: staging)
        let bundle = staging.appendingPathComponent(Self.bundleName, isDirectory: true)
        let data = bundle.appendingPathComponent("Data", isDirectory: true)
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let base = data.appendingPathComponent(Self.baseName)
        let hash = try Self.copyHashing(from: source, to: base, size: actual, progress: progress)
        guard let profile = profiles.first(where: { $0.sha256 == hash }) else {
            throw sameName != nil || profiles.count == 1 ? PureDarwinError.checksumMismatch : .unknownImage
        }
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: base.path)
        try fm.copyItem(at: resource("PureDarwinData/" + profile.sessionTemplate), to: data.appendingPathComponent(Self.sessionName))
        try fm.copyItem(at: efiTemplate(), to: data.appendingPathComponent(Self.efiName))
        try fm.copyItem(at: resource("PureDarwinData/" + profile.configTemplate), to: bundle.appendingPathComponent("config.plist"))
        try Data(profile.id.utf8).write(to: data.appendingPathComponent("puredarwin-profile.txt"))
        for name in [Self.sessionName, Self.efiName] {
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: data.appendingPathComponent(name).path)
        }
        try Task.checkCancellation()
        try fm.moveItem(at: bundle, to: vmURL)
    }

    /// Setzt Sitzung und UEFI-Variablen auf den Auslieferungsstand. Das Basisimage bleibt.
    func resetSession(profiles: [PureDarwinProfile]) throws {
        guard isInstalled else {
            throw PureDarwinError.notInstalled
        }
        let data = vmURL.appendingPathComponent("Data", isDirectory: true)
        let id = try String(contentsOf: data.appendingPathComponent("puredarwin-profile.txt"), encoding: .utf8)
        guard let profile = profiles.first(where: { $0.id == id }) else {
            throw PureDarwinError.unknownImage
        }
        for (template, name) in [(try resource("PureDarwinData/" + profile.sessionTemplate), Self.sessionName), (try efiTemplate(), Self.efiName)] {
            let fresh = data.appendingPathComponent(name + ".neu")
            try? FileManager.default.removeItem(at: fresh)
            try FileManager.default.copyItem(at: template, to: fresh)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fresh.path)
            _ = try FileManager.default.replaceItemAt(data.appendingPathComponent(name), withItemAt: fresh)
        }
    }

    private func efiTemplate() throws -> URL {
        try resource("qemu/edk2-arm-vars.fd")
    }

    static func copyHashing(from source: URL, to target: URL, size: Int64, progress: (Double) -> Void) throws -> String {
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let input = try FileHandle(forReadingFrom: source), output = try FileHandle(forWritingTo: target)
        defer { try? input.close(); try? output.close() }
        var hasher = SHA256(), done: Int64 = 0
        while true {
            try Task.checkCancellation()
            let count = try autoreleasepool { () -> Int in
                guard let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty else { return 0 }
                hasher.update(data: chunk)
                try output.write(contentsOf: chunk)
                return chunk.count
            }
            if count == 0 { break }
            done += Int64(count)
            progress(size > 0 ? Double(done) / Double(size) : 1)
        }
        try output.synchronize()
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
