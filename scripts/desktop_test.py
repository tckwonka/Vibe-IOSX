#!/usr/bin/env python3
"""Desktop-Abnahme in QEMU mit den Geraeten der App: anmelden, im Editor schreiben, lesen, ausschalten, neu starten.

Alles laeuft ueber Bildschirm, Tastatur und Maus; die serielle Konsole dient nur zum Nachpruefen.
desktop_test.py --image X.img|X.qcow2 --out ordner [--smp 4 --memory 2048 --display virtio-gpu-pci]
"""
import argparse, json, os, re, shutil, struct, subprocess, sys, time, zlib
from pathlib import Path
import guest_test as gt
from desktop_shell import key, text, move, button

PASSWORD = "puretest1"  # Wegwerfwert, gilt nur in der Testsitzung


def pixels(path):
    """Liest ein RGB-PNG von QEMU (8 Bit) und gibt Breite, Hoehe und die Zeilen zurueck."""
    d = path.read_bytes(); i, idat = 8, b""
    while i < len(d):
        n, t = struct.unpack(">I4s", d[i:i + 8]); body = d[i + 8:i + 8 + n]; i += 12 + n
        if t == b"IHDR": w, h, _, ct = struct.unpack(">IIBB", body[:10])
        elif t == b"IDAT": idat += body
    bpp = {2: 3, 6: 4}[ct]; raw = zlib.decompress(idat); stride = w * bpp; prev, rows = bytearray(stride), []
    for y in range(h):
        f = raw[y * (stride + 1)]; r = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for x in range(stride) if f else ():
            a = r[x - bpp] if x >= bpp else 0; b = prev[x]; c = prev[x - bpp] if x >= bpp else 0
            if f == 1: p = a
            elif f == 2: p = b
            elif f == 3: p = (a + b) // 2
            else:
                q = a + b - c; pa, pb, pc = abs(q - a), abs(q - b), abs(q - c)
                p = a if pa <= pb and pa <= pc else b if pb <= pc else c
            r[x] = (r[x] + p) & 255
        rows.append(bytes(r)); prev = r
    return w, h, bpp, rows


def colors(path):
    w, h, bpp, rows = pixels(path)
    return w, h, len({r[x:x + 3] for r in rows[::8] for x in range(0, w * bpp, bpp * 8)})


def dark_box(path):
    """Umriss der dunklen Terminalflaeche (oben, links, rechts), gemessen an Zeilen mit langem dunklem Stueck."""
    w, h, bpp, rows = pixels(path); best = None
    for y in range(40, h - 100):
        xs = [x for x in range(0, w, 2) if max(rows[y][x * bpp:x * bpp + 3]) < 60]
        if len(xs) > 250:
            best = best or [min(xs), y, max(xs)]
    if not best: raise RuntimeError("kein Terminalfenster gefunden")
    return best


def wait_picture(g, out, name, timeout, least=150):
    """Wartet auf ein farbiges Bild, das sich zwischen zwei Aufnahmen kaum noch aendert."""
    end, last = time.time() + timeout, None
    while time.time() < end:
        shot = out / f"{name}.png"; g.screenshot(shot); w, h, n = colors(shot); now = shot.stat().st_size
        if n >= least and last and abs(now - last) < now * 0.02:
            return round(time.time() - g.start, 1), f"{w}x{h}, {n} Farben"
        last = now
        for _ in range(4): g.pump(); time.sleep(0.3)
    raise TimeoutError(f"kein fertiges Bild nach {timeout} s")


def wait_desktop(g, out, name, timeout):
    """Wartet, bis das Terminalfenster offen ist und das Bild steht. Das Anmeldebild hat keine so grosse dunkle Flaeche."""
    end = time.time() + timeout
    while time.time() < end:
        t, d = wait_picture(g, out, name, max(1, end - time.time()))
        try: dark_box(out / f"{name}.png"); return t, d
        except RuntimeError: time.sleep(1)
    raise TimeoutError(f"kein Terminalfenster nach {timeout} s")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--image", required=True); p.add_argument("--out", required=True)
    p.add_argument("--smp", type=int, default=4); p.add_argument("--memory", type=int, default=2048)
    p.add_argument("--german", action="store_true", help="Gast hat deutsche Tastatur")
    p.add_argument("--display", default="virtio-gpu-pci"); p.add_argument("--timeout", type=int, default=240)
    root = Path(__file__).resolve().parent.parent
    p.add_argument("--qemu", default=str(root / ".tools/qemu/qemu-system-aarch64.exe"))
    p.add_argument("--qemu-img", default=str(root / ".tools/qemu/qemu-img.exe"))
    p.add_argument("--firmware", default=str(root / "work/utm-fw/edk2-new.fd"))
    p.add_argument("--vars", default=str(root / "work/utm-fw/edk2-arm-vars.fd"))
    p.add_argument("--pause", type=float, default=1, help="Faktor fuer die Wartezeiten zwischen Eingaben, fuer langsamere QEMU-Bauten")
    p.add_argument("--auto", action="store_true", help="Gast meldet sich selbst an (Zustand aus make_state.py)")
    p.add_argument("--state", help="Ordner aus make_state.py: der erste Start setzt diesen Zustand fort")
    a = p.parse_args()
    a.devices, a.cpu, a.highmem, a.accel, a.boot_timeout = "utm", "neoverse-n2", "on", "tcg,thread=multi", a.timeout
    out = Path(a.out).resolve(); shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
    disk, vfd = out / "session.qcow2", out / "vars.fd"
    subprocess.run([a.qemu_img, "create", "-q", "-f", "qcow2", "-F", "qcow2" if a.image.endswith("qcow2") else "raw",
                    "-b", str(Path(a.image).resolve()), str(disk)], check=True)
    shutil.copyfile(a.vars, vfd)
    if a.state:
        os.link(Path(a.image).resolve(), out / "puredarwin-base.qcow2")
        for n, t in (("session.qcow2", disk), ("vars.fd", vfd)): shutil.copyfile(Path(a.state) / n, t)
    results, g, word = [], None, f"Notiz {int(time.time()) % 100000}" + (" äöüß ÄÖÜ xyz @€ [{|}] \\~^`<>#'" if a.german else "")

    def report(name, ok, detail=""):
        results.append({"name": name, "status": "PASS" if ok else "FAIL", "detail": str(detail)})
        print(f"{results[-1]['status']}  {name}: {detail}", flush=True)
        if not ok: raise SystemExit

    def pause(seconds):
        end = time.time() + seconds * a.pause
        while time.time() < end: g.pump()

    def login(first):
        if a.auto:
            t, d = wait_desktop(g, out, f"{2 - first}-desktop", a.timeout); report(f"boot{2 - first}_desktop", True, f"{t} s, {d}")
            return pause(6)
        report(f"boot{2 - first}_anmeldebild", *(lambda r: (True, f"{r[0]} s, {r[1]}"))(wait_picture(g, out, f"{2 - first}-login", a.timeout)))
        if first:
            for _ in range(2): text(g, PASSWORD, a.german); key(g, "ret"); pause(3)
            # der Bildschirm wird zwischen Anmeldung und Schreibtisch kurz schwarz; ohne das gaelte das Anmeldebild als Schreibtisch
            end, shot = time.time() + 40 * a.pause, out / "1-wechsel.png"
            while time.time() < end:
                g.screenshot(shot)
                if colors(shot)[2] < 150: break
                g.pump(); time.sleep(0.2)
            else: raise TimeoutError("nach der Anmeldung kam kein Wechsel zum Schreibtisch")
        t, d = wait_picture(g, out, f"{2 - first}-desktop", a.timeout); report(f"boot{2 - first}_desktop", True, f"{t} s, {d}")
        pause(6)

    def typed(line):
        text(g, line, a.german); key(g, "ret"); pause(3)

    try:
        for first in (True, False):
            a.extra = ["-loadvm", "suspend"] if first and a.state else []
            g = gt.Guest(a, disk, vfd, out, f"boot{2 - first}"); login(first)
            if first:
                typed("nano notiz.txt"); text(g, word, a.german); pause(1); key(g, "ctrl", "o"); pause(1); key(g, "ret")
                pause(1); key(g, "ctrl", "x"); pause(2)
            else:
                typed("echo weiter >> notiz.txt")
            typed("cat notiz.txt; sync"); g.screenshot(out / f"{2 - first}-datei.png")
            if first:
                # hex, weil die serielle Konsole nur 7 Bit durchlaesst
                seen, _ = g.run("(unsetopt multibyte; s=$(</Users/user/notiz.txt); for ((i=1;i<=$#s;i++)) printf %02x \"'$s[i]\"; echo)", 60)
                seen = bytes.fromhex((re.findall(r"(?m)^\s*((?:[0-9a-f]{2}){8,})\s*$", seen) or [""])[-1]); want = word.encode()
                report("editor_datei", seen == want, seen.decode("utf-8", "replace").strip())
                mem, _ = g.run("ps ax -o rss | awk '{s+=$1} END {print int(s/1024)}'; vm_stat | grep free", 60); print("INFO  speicher:", mem.strip()[-80:].replace("\n", " "))
            if first:
                # Fenster an der Titelleiste ziehen: danach muss sein Terminalschwarz an der neuen Stelle liegen
                before, after = (out / f"1-{n}.png" for n in ("vor-ziehen", "nach-ziehen")); g.screenshot(before); a0 = dark_box(before)
                x, y = (a0[0] + a0[2]) / 2, a0[1] - 14; move(g, x / 1280, y / 800); pause(0.5); button(g, "left", True); pause(0.5)
                for i in range(1, 9): move(g, (x + 30 * i) / 1280, (y - 16 * i) / 800); pause(0.1)
                pause(0.3); button(g, "left", False); pause(2); g.screenshot(after); b0 = dark_box(after)
                report("fenster_ziehen", abs(b0[0] - a0[0] - 240) <= 8 and abs(b0[1] - a0[1] + 128) <= 8, f"{a0[:2]} -> {b0[:2]}, erwartet +240/-128")
                zone, _ = g.run("date +%Z", 60); print("INFO  zeitzone:", zone.split()[-1:])
            # Ausschalten ueber das Systemmenue
            w, h, *_ = pixels(out / f"{2 - first}-desktop.png")
            for x, y in ((18, 13), (57, 187)):
                move(g, x / w, y / h); pause(0.7); button(g, "left", True); pause(0.3); button(g, "left", False); pause(2)
                g.screenshot(out / f"{2 - first}-menue.png") if y == 13 else None
            end = time.time() + 90 * a.pause
            while g.proc.poll() is None and time.time() < end:
                g.pump()
                if end - time.time() < 84 * a.pause and not (out / f"{2 - first}-aus.png").exists(): g.screenshot(out / f"{2 - first}-aus.png")
            code = g.proc.poll(); clean, detail = gt.root_clean(a.qemu_img, disk, out / "sb.raw") if code is not None else (False, "")
            report(f"ausschalten{2 - first}", code == 0 and clean, f"QEMU-Exit={code}, {detail}")
        # Inhalt nach dem zweiten Start aus dem Dateisystem lesen: das Rohimage enthaelt Wort und Zusatz direkt hintereinander
        raw = out / "end.raw"; subprocess.run([a.qemu_img, "convert", "-O", "raw", str(disk), str(raw)], check=True)
        needle, found, tail = f"{word}\nweiter\n".encode(), False, b""
        with open(raw, "rb") as f:
            while b := f.read(1 << 24):
                if needle in tail + b: found = True; break
                tail = b[-64:]
        raw.unlink(); report("datei_nach_neustart", found, needle)
    except SystemExit: pass
    except Exception as e:
        results.append({"name": "abbruch", "status": "FAIL", "detail": repr(e)}); print("FAIL  abbruch:", repr(e))
    finally:
        if g and g.proc.poll() is None: g.proc.kill()
    (out / "ergebnis.json").write_text(json.dumps(results, indent=2, ensure_ascii=False), "utf-8")
    sys.exit(any(r["status"] != "PASS" for r in results))


if __name__ == "__main__":
    main()
