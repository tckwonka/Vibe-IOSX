#!/usr/bin/env python3
"""Prueft den Austausch-Dienst der App (ios/overlay/.../PureDarwinExchange.swift) in Linux: Regeln, Fehlerfaelle, Dateien.

exchange_test.py <programm>; gebaut mit swiftc aus PureDarwinExchange.swift und scripts/exchange/main.swift.
"""
import base64, hashlib, http.client, os, socket, subprocess, sys, tempfile, threading, time
from pathlib import Path

T = "0123456789abcdef" * 2
PORT = 48621
root = Path(tempfile.mkdtemp()); box = root / "Austausch"
proc = subprocess.Popen([sys.argv[1], str(box), T, str(PORT), "004711"], stdout=subprocess.PIPE, text=True)
bad = 0


def check(name, ok, detail=""):
    global bad
    bad += not ok
    print("PASS" if ok else "FAIL", name, "" if ok else detail, flush=True)


def call(method, path, body=None, name=None, token=T, headers=None):
    c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=20)
    h = dict(headers or {})
    if name is not None: h["X-Name"] = base64.b64encode(name.encode()).decode()
    c.request(method, f"/{token}/{path}", body, h)
    r = c.getresponse()
    return r.status, r.read()


def raw(data, half=False):
    s = socket.create_connection(("127.0.0.1", PORT), 5); s.sendall(data)
    if half: s.shutdown(socket.SHUT_WR)
    out = b""
    while d := s.recv(4096): out += d
    return out


try:
    check("Start und Neustart", proc.stdout.readline().strip() == "bereit")
    blob = os.urandom(3_000_000)
    s, b = call("PUT", "file", blob, "Grüße an dich.bin"); check("Senden mit Umlaut und Leerzeichen", s == 200 and (box / "Grüße an dich.bin").read_bytes() == blob, (s, b))
    s, b = call("PUT", "file", b"neu", "Grüße an dich.bin")
    check("Vorhandene Datei bleibt", s == 200 and (box / "Grüße an dich.bin").read_bytes() == blob and (box / "Grüße an dich 2.bin").read_bytes() == b"neu", (s, b))
    s, b = call("GET", "list"); check("Liste", b.decode().split("\n")[:-1] == ["Grüße an dich 2.bin", "Grüße an dich.bin"], b)
    s, b = call("GET", "file", name="Grüße an dich.bin"); check("Holen", s == 200 and b == blob, s)
    s, b = call("PUT", "file", b"", "leer.txt"); check("Leere Datei", s == 200 and (box / "leer.txt").read_bytes() == b"", (s, b))
    for token in ("f" * 32, T[:-1], "x"):
        s, b = call("GET", "list", token=token); check("Falsches Geheimnis abgelehnt", s == 403 and b"bin" not in b, s)
    def pair(code):
        c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=20); c.request("GET", "/" + code); r = c.getresponse(); return r.status, r.read().decode()
    s, b = pair("004711"); check("Code liefert das Geheimnis", s == 200 and T in b, s)
    check("Falsche Codes ohne Geheimnis", all(s == 403 and T not in b and b.startswith("echo '") for s, b in map(pair, ("4711", "0047110", "111111", "%30")))); s, b = pair("004711")
    check("Vier Fehlversuche sperren nicht", s == 200, s); pair("222222"); s, b = pair("004711"); check("Fuenf Fehlversuche sperren", s == 403 and T not in b, s)
    (root / "geheim.txt").write_text("privat"); os.symlink(root / "geheim.txt", box / "verweis.txt")
    for n in ("../geheim.txt", "..", ".", "", ".versteckt", "/etc/passwd", "a\nb"):
        s, _ = call("PUT", "file", b"x", n); t, _ = call("GET", "file", name=n)
        check(f"Name abgelehnt {n!r}", s == 400 and t == 404, (s, t))
    s, b = call("GET", "file", name="verweis.txt"); check("Verweis nach draussen abgelehnt", s == 404 and b"privat" not in b, (s, b))
    check("Nichts ausserhalb veraendert", sorted(p.name for p in root.iterdir()) == ["Austausch", "geheim.txt"] and (root / "geheim.txt").read_text() == "privat")
    s, b = call("PUT", "text", "äöü € 你好".encode()); check("Text", s == 200 and Path(str(box) + ".text").read_text("utf-8") == "äöü € 你好", (s, b))
    s, _ = call("PUT", "text", b"\xff\xfe"); check("Kein UTF-8", s == 400, s)
    check("Zu langer Text", b" 413 " in raw(f"PUT /{T}/text HTTP/1.1\r\nContent-Length: 1048577\r\n\r\n".encode()))
    n = base64.b64encode(b"halb.bin").decode()
    out = raw(f"PUT /{T}/file HTTP/1.1\r\nX-Name: {n}\r\nContent-Length: 1000\r\n\r\nabc".encode(), half=True)
    check("Abgebrochene Datei hinterlaesst nichts", b" 400 " in out and not [p for p in box.iterdir() if "halb" in p.name or p.name.endswith(".teil")], out)
    for junk in (b"\r\n\r\n", b"GET\r\n\r\n", b"\x00\xff\xff\r\n\r\n", b"A" * 20000, f"PUT /{T}/file HTTP/1.1\r\nX-Name: {n}\r\nContent-Length: -5\r\n\r\n".encode(),
                 f"PUT /{T}/file HTTP/1.1\r\nX-Name: {n}\r\nContent-Length: 1\r\n\r\nabc".encode()):
        try: out = raw(junk)
        except ConnectionError: out = b" 400 "
        check(f"Unsinn abgelehnt {junk[:12]!r}", b" 200 " not in out, out)
    results = []
    ts = [threading.Thread(target=lambda i=i: results.append(call("PUT", "file", bytes([i]) * 200_000, "gleich.bin")[0])) for i in range(12)]
    [t.start() for t in ts]; [t.join() for t in ts]
    got = sorted(p.read_bytes()[:1] for p in box.glob("gleich*.bin") if p.stat().st_size == 200_000)
    check("Zwoelf gleichzeitig, keine geht verloren", results == [200] * 12 and got == [bytes([i]) for i in range(12)], (results, len(got)))
    check("Dienst laeuft noch", proc.poll() is None and call("GET", "list")[0] == 200)
finally:
    proc.kill()
print("FAIL" if bad else "PASS", "gesamt")
sys.exit(bool(bad))
