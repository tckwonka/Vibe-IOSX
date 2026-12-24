// PureDarwin Phone, Apache-2.0. Ergaenzung zu UTM, siehe NOTICE.
import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Kurzer Code, mit dem der Gast einmal das lange Geheimnis abholt. Ein langer Befehl waere auf einem langsamen Gast
/// nicht sicher einzufuegen, weil dort Tastendruecke verloren gehen. Deshalb gilt der Code nur begrenzt und fuer wenige Versuche.
final class PureDarwinPairing: @unchecked Sendable {
    static let lifetime: TimeInterval = 3600  // der Gast muss in dieser Zeit erst noch starten
    let code: String
    private let end: Date
    private var attempts = 5
    private let lock = NSLock()

    init(code: String = String(format: "%06d", Int.random(in: 0..<1_000_000)), lifetime: TimeInterval = PureDarwinPairing.lifetime) {
        self.code = code
        end = Date().addingTimeInterval(lifetime)
    }

    func accepts(_ given: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard attempts > 0, Date() < end else { return false }
        if given == code { return true }
        attempts -= 1
        return false
    }

    /// Dieser Befehl richtet im Gast das Kommando "iphone" ein.
    func command(port: UInt16 = PureDarwinExchange.port) -> String {
        "curl -s 10.0.2.2:\(port)/\(code)|sh"
    }
}

/// Tauscht Dateien und Text mit dem Gast aus.
///
/// Der Dienst lauscht nur auf 127.0.0.1. Der Gast erreicht ihn ueber das virtuelle Netzwerk unter 10.0.2.2.
/// Auch andere Apps auf dem iPhone kommen an diesen Port, deshalb beginnt jeder Pfad mit einem Geheimnis.
/// Benutzt nur Foundation und Sockets, damit scripts/exchange_test.py denselben Code am PC gegen den Gast testen kann.
final class PureDarwinExchange: @unchecked Sendable {
    static let port: UInt16 = 48620
    static let maxText = 1 << 20
    static let folderName = "Austausch"

    let folder: URL
    let token: String
    var pairing: PureDarwinPairing? {
        get { lock.lock(); defer { lock.unlock() }; return currentPairing }
        set { lock.lock(); currentPairing = newValue; lock.unlock() }
    }
    private var currentPairing: PureDarwinPairing?
    private let onText: @Sendable (String) -> Void
    private let lock = NSLock()
    private var listener: Int32 = -1

    init(folder: URL, token: String, onText: @escaping @Sendable (String) -> Void) {
        self.folder = folder
        self.token = token
        self.onText = onText
    }

    static func newToken() -> String {
        var random = SystemRandomNumberGenerator()
        return (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &random)) }.joined()
    }

    // MARK: Dienst

    /// Startet den Dienst neu. iOS schliesst den Socket, wenn die App im Hintergrund angehalten wird.
    @discardableResult
    func start(port: UInt16 = PureDarwinExchange.port) -> Bool {
        stop()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { return false }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(fd, 8) == 0 else {
            close(fd)
            return false
        }
        lock.lock(); listener = fd; lock.unlock()
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    break
                }
                guard let self = self else { close(client); break }
                Thread.detachNewThread { self.serve(client) }
            }
        }
        return true
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        guard listener >= 0 else { return }
        shutdown(listener, Int32(SHUT_RDWR))
        close(listener)
        listener = -1
    }

    deinit { stop() }

    // MARK: Anfragen

    private struct Request {
        var method = "", path = ""
        var headers: [String: String] = [:]
        var rest = Data()
    }

    private func serve(_ fd: Int32) {
        defer { close(fd) }
        var limit = timeval(tv_sec: 60, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        #if !canImport(Glibc)
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        #endif
        guard let request = readRequest(fd) else { return reply(fd, 400, "Anfrage nicht lesbar\n") }
        let parts = request.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if request.method == "GET", parts.count == 1 {
            guard pairing?.accepts(parts[0]) == true else {
                return reply(fd, 403, "echo 'Der Code gilt nicht. Bitte in der App einen neuen Kopplungsbefehl kopieren.'\n")
            }
            return reply(fd, 200, Self.guestScript(token: token, port: request.headers["host"]?.split(separator: ":").last.flatMap { UInt16($0) } ?? Self.port))
        }
        guard parts.count == 2, Self.equal(parts[0], token) else { return reply(fd, 403, "Nicht gekoppelt\n") }
        let name = request.headers["x-name"].flatMap { Data(base64Encoded: $0) }.flatMap { String(data: $0, encoding: .utf8) }
        switch (request.method, parts[1]) {
        case ("GET", "list"):
            reply(fd, 200, names().map { $0 + "\n" }.joined())
        case ("GET", "file"):
            guard let name = name.flatMap(Self.safeName), names().contains(name) else { return reply(fd, 404, "Datei nicht gefunden\n") }
            send(fd, file: folder.appendingPathComponent(name))
        case ("PUT", "file"):
            guard let name = name.flatMap(Self.safeName) else { return reply(fd, 400, "Ungültiger Dateiname\n") }
            guard let length = request.headers["content-length"].flatMap({ Int64($0) }), length >= 0 else { return reply(fd, 411, "Länge fehlt\n") }
            receive(fd, request, name: name, length: length)
        case ("PUT", "text"):
            guard let length = request.headers["content-length"].flatMap({ Int($0) }), length >= 0 else { return reply(fd, 411, "Länge fehlt\n") }
            guard length <= Self.maxText else { return reply(fd, 413, "Der Text ist zu lang (höchstens 1 MB)\n") }
            goAhead(fd, request)
            var data = request.rest
            while data.count < length, let more = Self.read(fd, min(65536, length - data.count)) { data.append(more) }
            guard data.count == length, let text = String(data: data, encoding: .utf8) else { return reply(fd, 400, "Kein vollständiger Text\n") }
            onText(text)
            reply(fd, 200, "Text liegt in der Zwischenablage des iPhones\n")
        default:
            reply(fd, 404, "Unbekannt\n")
        }
    }

    /// Schreibt neben das Ziel und benennt erst um, wenn alles da ist. Vorhandene Dateien bleiben.
    private func receive(_ fd: Int32, _ request: Request, name: String, length: Int64) {
        let fm = FileManager.default
        let part = folder.appendingPathComponent(".\(UUID().uuidString).teil")
        defer { try? fm.removeItem(at: part) }
        guard fm.createFile(atPath: part.path, contents: nil), let output = try? FileHandle(forWritingTo: part) else {
            return reply(fd, 500, "Der Ordner auf dem iPhone ist nicht beschreibbar\n")
        }
        defer { try? output.close() }
        goAhead(fd, request)
        do {
            var left = length - Int64(request.rest.count)
            guard left >= 0 else { return reply(fd, 400, "Länge stimmt nicht\n") }
            try output.write(contentsOf: request.rest)
            while left > 0 {
                guard let chunk = Self.read(fd, Int(min(left, 1 << 18))) else { return reply(fd, 400, "Übertragung abgebrochen\n") }
                try output.write(contentsOf: chunk)
                left -= Int64(chunk.count)
            }
            try output.synchronize()
            lock.lock(); defer { lock.unlock() }
            let target = freeName(name)
            try fm.moveItem(at: part, to: folder.appendingPathComponent(target))
            reply(fd, 200, "Auf dem iPhone gespeichert: \(target)\n")
        } catch {
            reply(fd, 507, "Speichern auf dem iPhone fehlgeschlagen\n")
        }
    }

    private func send(_ fd: Int32, file: URL) {
        guard let input = try? FileHandle(forReadingFrom: file), let size = try? input.seekToEnd(), (try? input.seek(toOffset: 0)) != nil else {
            return reply(fd, 500, "Datei nicht lesbar\n")
        }
        defer { try? input.close() }
        guard Self.write(fd, Data("HTTP/1.1 200 OK\r\nContent-Length: \(size)\r\nConnection: close\r\n\r\n".utf8)) else { return }
        while let chunk = try? input.read(upToCount: 1 << 18), !chunk.isEmpty {
            guard Self.write(fd, chunk) else { return }
        }
    }

    private func goAhead(_ fd: Int32, _ request: Request) {
        if request.headers["expect"]?.lowercased() == "100-continue" { _ = Self.write(fd, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }
    }

    private func reply(_ fd: Int32, _ status: Int, _ text: String) {
        let body = Data(text.utf8)
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Fehler")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        _ = Self.write(fd, Data(head.utf8) + body)
    }

    private func readRequest(_ fd: Int32) -> Request? {
        var data = Data()
        let end = Data("\r\n\r\n".utf8)
        while true {
            if let range = data.range(of: end) {
                guard let head = String(data: data[..<range.lowerBound], encoding: .utf8) else { return nil }
                var lines = head.components(separatedBy: "\r\n")
                let first = lines.removeFirst().split(separator: " ")
                guard first.count == 3 else { return nil }
                var request = Request(method: String(first[0]), path: String(first[1]))
                for line in lines {
                    guard let colon = line.firstIndex(of: ":") else { return nil }
                    request.headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
                request.rest = Data(data[range.upperBound...])
                return request
            }
            guard data.count < 16384, let more = Self.read(fd, 4096) else { return nil }
            data.append(more)
        }
    }

    // MARK: Hilfen

    func names() -> [String] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return all.filter { (try? $0.resourceValues(forKeys: keys).isRegularFile) == true }.map(\.lastPathComponent).sorted()
    }

    /// Nur ein einzelner sichtbarer Dateiname, nie ein Pfad aus dem Ordner hinaus.
    static func safeName(_ name: String) -> String? {
        guard !name.isEmpty, name.utf8.count <= 200, !name.hasPrefix("."), !name.contains("/"),
              !name.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return nil }
        return name
    }

    private func freeName(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var candidate = name, number = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = "\(base) \(number)" + (ext.isEmpty ? "" : ".\(ext)")
            number += 1
        }
        return candidate
    }

    private static func equal(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        return a.count == b.count && zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func read(_ fd: Int32, _ count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        while true {
            let n = recv(fd, &buffer, count, 0)
            if n > 0 { return Data(buffer[0..<n]) }
            if n < 0 && errno == EINTR { continue }
            return nil
        }
    }

    private static func write(_ fd: Int32, _ data: Data) -> Bool {
        #if canImport(Glibc)
        let flags = Int32(MSG_NOSIGNAL)
        #else
        let flags: Int32 = 0
        #endif
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            var offset = 0
            while offset < raw.count {
                #if canImport(Glibc)
                let n = Glibc.send(fd, raw.baseAddress! + offset, raw.count - offset, flags)
                #else
                let n = Darwin.send(fd, raw.baseAddress! + offset, raw.count - offset, flags)
                #endif
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
    }

    /// Das Kommando im Gast. Es wird im Benutzerordner abgelegt und braucht kein neues Image.
    static func guestScript(token: String, port: UInt16) -> String {
        #"""
        mkdir -p "$HOME/bin" && cat > "$HOME/bin/iphone" <<'IPHONE'
        #!/bin/sh
        # Dateien und Text mit dem iPhone austauschen
        U=http://10.0.2.2:\#(port)/\#(token)
        b64() { printf %s "$1" | openssl base64 -A; }
        call() { curl -sS --fail-with-body "$@" || { echo "Nicht geklappt. Ist die App offen? Sonst neu koppeln." >&2; return 1; }; }
        case "$1" in
        senden)
          shift; [ $# -gt 0 ] || { echo "iphone senden DATEI ..." >&2; exit 1; }
          r=0
          for f in "$@"; do
            [ -f "$f" ] || { echo "Keine Datei: $f" >&2; r=1; continue; }
            call -T "$f" -H "X-Name: $(b64 "$(basename "$f")")" "$U/file" || r=1
          done; exit $r ;;
        holen)
          [ -n "$2" ] || { call "$U/list"; exit $?; }
          [ ! -e "$2" ] || { echo "Gibt es hier schon: $2" >&2; exit 1; }
          case "$2" in */*) echo "Nur der Dateiname, ohne Ordner" >&2; exit 1 ;; esac
          t=".iphone.$$"
          if curl -sS -f -o "$t" -H "X-Name: $(b64 "$2")" "$U/file"; then mv "$t" "$2" && echo "Geholt: $2"
          else rm -f "$t"; echo "Nicht geholt: $2" >&2; exit 1; fi ;;
        text)
          shift; t="${TMPDIR:-/tmp}/iphone.$$"; trap 'rm -f "$t"' EXIT
          (umask 077; if [ $# -gt 0 ]; then printf %s "$*"; else cat; fi > "$t")
          call -T "$t" "$U/text" ;;
        *)
          echo "iphone senden DATEI ...   Dateien aufs iPhone, Ordner Austausch"
          echo "iphone holen              zeigt die Dateien im Ordner Austausch"
          echo "iphone holen NAME         holt eine Datei hierher"
          echo "iphone text WORTE         Text in die Zwischenablage des iPhones"
          echo "BEFEHL | iphone text      Ausgabe eines Befehls dorthin" ;;
        esac
        IPHONE
        chmod 700 "$HOME/bin/iphone"
        grep -qs 'HOME/bin' "$HOME/.zshrc" || echo 'export PATH="$HOME/bin:$PATH"' >> "$HOME/.zshrc"
        echo "Fertig. Neues Terminal oeffnen und iphone eintippen."

        """#
    }
}
