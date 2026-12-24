// PureDarwin Phone, Apache-2.0.
import CryptoKit
import XCTest
@testable import UTM

/// Import, Zuruecksetzen, VM-Konfiguration und Monitor-Aufteilung. Die Images sind kleine Testdaten.
@MainActor
final class PureDarwinTests: XCTestCase {
    private var root: URL!
    private var documents: URL!
    private var resources: URL!
    private let content = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    private var profile: PureDarwinProfile!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("pd-\(UUID().uuidString)", isDirectory: true)
        documents = root.appendingPathComponent("Documents", isDirectory: true)
        resources = root.appendingPathComponent("App", isDirectory: true)
        for dir in ["Documents", "App/PureDarwinData", "App/qemu"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        try Data("session".utf8).write(to: resources.appendingPathComponent("PureDarwinData/session.qcow2"))
        try Data("config".utf8).write(to: resources.appendingPathComponent("PureDarwinData/config.plist"))
        try Data("efi".utf8).write(to: resources.appendingPathComponent("qemu/edk2-arm-vars.fd"))
        let hash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        profile = PureDarwinProfile(id: "test", name: "Test", version: "1", fileName: "test.qcow2", sha256: hash,
                                    size: Int64(content.count), sessionTemplate: "session.qcow2", configTemplate: "config.plist")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func installer(space: Int64 = .max) -> PureDarwinInstaller {
        PureDarwinInstaller(documents: documents, resources: resources, availableSpace: { space })
    }

    private func image(_ data: Data, name: String = "test.qcow2") throws -> URL {
        let url = root.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func file(_ name: String) -> URL {
        installer().vmURL.appendingPathComponent("Data/" + name)
    }

    private func assertNothingInstalled(line: UInt = #line) throws {
        XCTAssertFalse(installer().isInstalled, line: line)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: documents.path), [], line: line)
    }

    func testInstallSeparatesBaseSessionAndFirmwareVariables() throws {
        var last = 0.0
        try installer().install(from: image(content), profiles: [profile]) { last = $0 }
        XCTAssertEqual(last, 1)
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.baseName)), content)
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.sessionName)), Data("session".utf8))
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.efiName)), Data("efi".utf8))
        let mode = try FileManager.default.attributesOfItem(atPath: file(PureDarwinInstaller.baseName).path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o444)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: documents.path), [PureDarwinInstaller.bundleName])
    }

    func testDamagedImageIsRejected() throws {
        var damaged = content
        damaged[1234] ^= 1
        XCTAssertThrowsError(try installer().install(from: image(damaged), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .checksumMismatch)
        }
        try assertNothingInstalled()
    }

    func testTruncatedImageIsRejected() throws {
        XCTAssertThrowsError(try installer().install(from: image(content.prefix(1000)), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .wrongSize(expected: Int64(content.count), actual: 1000))
        }
        try assertNothingInstalled()
    }

    func testForeignFileIsRejected() throws {
        XCTAssertThrowsError(try installer().install(from: image(Data([1, 2, 3]), name: "foto.jpg"), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .unknownImage)
        }
        try assertNothingInstalled()
    }

    func testTooLittleSpaceIsReportedBeforeCopying() throws {
        XCTAssertThrowsError(try installer(space: 1000).install(from: image(content), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .notEnoughSpace(needed: Int64(content.count) + PureDarwinInstaller.reserve, available: 1000))
        }
        try assertNothingInstalled()
    }

    func testMissingResourceLeavesNothingBehind() throws {
        try FileManager.default.removeItem(at: resources.appendingPathComponent("qemu/edk2-arm-vars.fd"))
        XCTAssertThrowsError(try installer().install(from: image(content), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .missingResource("qemu/edk2-arm-vars.fd"))
        }
        try assertNothingInstalled()
    }

    func testCancelledImportLeavesNothingBehind() async throws {
        let installer = self.installer(), source = try image(content), profile = self.profile!
        let task = Task.detached {
            while !Task.isCancelled { await Task.yield() }
            try installer.install(from: source, profiles: [profile])
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Import lief trotz Abbruch durch")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        try assertNothingInstalled()
    }

    func testSecondImportKeepsTheSession() throws {
        try installer().install(from: image(content), profiles: [profile])
        try Data("benutzerdaten".utf8).write(to: file(PureDarwinInstaller.sessionName))
        XCTAssertThrowsError(try installer().install(from: image(content), profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .alreadyInstalled)
        }
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.sessionName)), Data("benutzerdaten".utf8))
    }

    func testResetRestoresSessionAndKeepsBase() throws {
        XCTAssertThrowsError(try installer().resetSession(profiles: [profile])) {
            XCTAssertEqual($0 as? PureDarwinError, .notInstalled)
        }
        try installer().install(from: image(content), profiles: [profile])
        try Data("alt".utf8).write(to: file(PureDarwinInstaller.sessionName))
        try Data("alt".utf8).write(to: file(PureDarwinInstaller.efiName))
        try installer().resetSession(profiles: [profile])
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.sessionName)), Data("session".utf8))
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.efiName)), Data("efi".utf8))
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.baseName)), content)
    }

    /// Image mit angehaengtem Zustand, gepackt wie von scripts/pack_state.py
    private func readyImage() throws -> (URL, PureDarwinProfile) {
        let efi = try XCTUnwrap(Data(base64Encoded: "/Td6WFoAAAFpIt42AgAhARYAAAB0L+Wj5hp/AIddAD0dSrH1kNUGFNz7M3gKP9vEM3E6AjUkU8DhhD1cYox2fU2XOl04H1ZjJukLG8z+6qd6XeNDDc7G5coef3jcBnhBxjMJEBlxibPwdPhHArTp3jigp7RK9YcHklNr9rY8ESfIgxQhbtHVevM+FFNidqxZ5OVbBQj5x9qt/PtSK3TNHlq4LcSzAAAAJ3bfUwABnwGAtRgAYkvSvj4wDYsCAAAAAAFZWg=="))
        let session = try XCTUnwrap(Data(base64Encoded: "/Td6WFoAAAFpIt42AgAhARYAAAB0L+WjAQAGc2l0enVuZwAAxFVVHQABGwcS69QXkEKZDQEAAAAAAVla"))
        let all = content + efi + session
        var ready = profile!
        ready.size = Int64(all.count)
        ready.sha256 = SHA256.hash(data: all).map { String(format: "%02x", $0) }.joined()
        ready.state = [.init(name: PureDarwinInstaller.efiName, offset: Int64(content.count), size: Int64(efi.count), unpackedSize: 400000),
                       .init(name: PureDarwinInstaller.sessionName, offset: Int64(content.count + efi.count), size: Int64(session.count), unpackedSize: 7)]
        return (try image(all), ready)
    }

    func testReadyStateIsUnpackedAndRestoredByReset() throws {
        let (url, ready) = try readyImage()
        let state = Data(String(repeating: "zustand!", count: 50_000).utf8)
        var last = 0.0
        try installer().install(from: url, profiles: [profile, ready]) { last = $0 }
        XCTAssertEqual(last, 1)
        XCTAssertTrue(installer().hasReadyState(profiles: [ready]))
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.efiName)), state)
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.sessionName)), Data("sitzung".utf8))
        for name in [PureDarwinInstaller.efiName, PureDarwinInstaller.sessionName] { try Data("alt".utf8).write(to: file(name)) }
        XCTAssertThrowsError(try installer(space: 10).resetSession(profiles: [ready]))
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.efiName)), Data("alt".utf8))
        try installer().resetSession(profiles: [ready])
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.efiName)), state)
        XCTAssertEqual(try Data(contentsOf: file(PureDarwinInstaller.sessionName)), Data("sitzung".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file(PureDarwinInstaller.efiName + ".neu").path))
    }

    func testWrongStateLeavesNothingBehind() throws {
        var (url, ready) = try readyImage()
        ready.state![0].unpackedSize += 1
        XCTAssertThrowsError(try installer().install(from: url, profiles: [ready]))
        try assertNothingInstalled()
    }

    func testSourceInAppFolderIsFound() throws {
        XCTAssertNil(installer().findSource(profiles: [profile]))
        try content.write(to: documents.appendingPathComponent("test.qcow2"))
        XCTAssertEqual(installer().findSource(profiles: [profile])?.lastPathComponent, "test.qcow2")
    }

    /// Die mit der App ausgelieferten Profile muessen von UTM lesbar sein und das getestete Board ergeben.
    func testBundledProfilesProduceTheTestedMachine() throws {
        let bundle = try XCTUnwrap(Bundle.main.resourceURL)
        let profiles = try PureDarwinInstaller.profiles(in: bundle)
        XCTAssertFalse(profiles.isEmpty)
        for profile in profiles {
            let data = bundle.appendingPathComponent("PureDarwinData")
            XCTAssertTrue(FileManager.default.fileExists(atPath: data.appendingPathComponent(profile.sessionTemplate).path))
            let vm = root.appendingPathComponent(profile.id + ".utm", isDirectory: true)
            try FileManager.default.createDirectory(at: vm.appendingPathComponent("Data"), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: data.appendingPathComponent(profile.configTemplate), to: vm.appendingPathComponent("config.plist"))
            let config = try XCTUnwrap(UTMQemuConfiguration.load(from: vm) as? UTMQemuConfiguration)
            let list = QEMUArgumentList(config.allArguments)
            let machine = Set(QEMUArgumentList.options(try XCTUnwrap(list.values(of: "-machine").first)))
            XCTAssertTrue(machine.isSuperset(of: ["virt", "gic-version=3", "virtualization=off"]), "\(machine)")
            XCTAssertEqual(list.values(of: "-cpu"), ["neoverse-n2"])
            XCTAssertEqual(list.devices(ofType: "ramfb").count + list.devices(ofType: "virtio-gpu-pci").count, 1)
            XCTAssertEqual(list.devices(ofType: "virtio-blk-pci").count, 1)
            XCTAssertEqual(list.devices(ofType: "usb-kbd,bus=usb-bus.0").count + list.devices(ofType: "usb-kbd").count, 1)
            XCTAssertTrue(list.values(of: "-drive").contains { $0.contains(PureDarwinInstaller.sessionName) })
            // Der mitgelieferte Zustand passt nur zu dieser Reihenfolge, sie steht genauso in scripts/guest_test.py
            let devices = list.values(of: "-device").map { String($0.prefix { $0 != "," }) }
            let display = list.devices(ofType: "ramfb").isEmpty ? "virtio-gpu-pci" : "ramfb"
            XCTAssertEqual(devices, ["virtio-net-pci", display, "nec-usb-xhci", "usb-tablet", "usb-mouse", "usb-kbd",
                                     "virtio-blk-pci", "virtio-serial", "virtserialport", "virtio-rng-pci"])
        }
    }

    func testBaseImageSurvivesUtmCleanup() {
        XCTAssertTrue(UTMQemuConfiguration.isProtectedFile(PureDarwinInstaller.baseName))
        XCTAssertTrue(UTMQemuConfiguration.isProtectedFile("puredarwin-profile.txt"))
        XCTAssertFalse(UTMQemuConfiguration.isProtectedFile("verwaist.qcow2"))
    }

    func testDeckAppearsOnlyWhileTheMonitorShowsTheGuest() throws {
        let size = CGSize(width: 402, height: 874)
        XCTAssertNil(ExternalDisplayDeck.layout(for: size, isExternalShowingGuest: false))
        XCTAssertNil(ExternalDisplayDeck.layout(for: .zero, isExternalShowingGuest: true))
        let layout = try XCTUnwrap(ExternalDisplayDeck.layout(for: size, isExternalShowingGuest: true))
        XCTAssertEqual(layout.frame.maxY, size.height)
        XCTAssertGreaterThan(layout.frame.height, size.height / 2)
    }

    private func typed(_ text: String) -> [Int] {
        var events: [Int] = []
        let done = expectation(description: "getippt")
        VMKeyboardMap().mapText(text, toKeyUp: { events.append(-$0) }, keyDown: { events.append($0) }) { done.fulfill() }
        wait(for: [done], timeout: 5)
        return events
    }

    func testScreenKeyboardTypesGermanForTheGuest() {
        UserDefaults.standard.set(true, forKey: "PDGermanGuest")
        defer { UserDefaults.standard.removeObject(forKey: "PDGermanGuest") }
        XCTAssertEqual(typed("z"), [0x15, -0x15])
        XCTAssertEqual(typed("Ä"), [0x2A, 0x28, -0x28, -0x2A])
        XCTAssertEqual(typed("@"), [0xE038, 0x26, -0x26, -0xE038])
        XCTAssertEqual(typed("\\"), [0x2A, 0xE038, 0x08, -0x08, -0xE038, -0x2A])
        XCTAssertEqual(typed("~"), [0xE038, 0x31, -0x31, -0xE038])
        UserDefaults.standard.set(false, forKey: "PDGermanGuest")
        XCTAssertEqual(typed("z"), [0x2C, -0x2C])
    }

    /// Der Dienst selbst wird am PC gegen den Gast geprueft (scripts/exchange_test.py), hier Start und eine echte Anfrage in der App.
    func testExchangeServesFiles() async throws {
        let folder = documents.appendingPathComponent("Austausch", isDirectory: true)
        let exchange = PureDarwinExchange(folder: folder, token: "abc") { _ in }
        defer { exchange.stop() }
        XCTAssertTrue(exchange.start(port: 48721))
        XCTAssertTrue(exchange.start(port: 48721), "Neustart nach dem Hintergrund")
        try Data("hallo".utf8).write(to: folder.appendingPathComponent("a.txt"))
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config)
        let (list, _) = try await session.data(from: URL(string: "http://127.0.0.1:48721/abc/list")!)
        XCTAssertEqual(String(decoding: list, as: UTF8.self), "a.txt\n")
        let (_, refused) = try await session.data(from: URL(string: "http://127.0.0.1:48721/falsch/list")!)
        XCTAssertEqual((refused as? HTTPURLResponse)?.statusCode, 403)
        exchange.pairing = PureDarwinPairing(code: "004711")
        let (script, _) = try await session.data(from: URL(string: "http://127.0.0.1:48721/004711")!)
        XCTAssertTrue(String(decoding: script, as: UTF8.self).contains("abc"))
        XCTAssertNil(PureDarwinExchange.safeName("../a.txt"))
    }
}
