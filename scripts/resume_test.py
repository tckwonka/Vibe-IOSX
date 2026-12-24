#!/usr/bin/env python3
"""Speichert eine laufende Desktop-Sitzung und setzt sie in einem neuen QEMU fort, so wie UTM es beim Anhalten tut.

resume_test.py <image> <ausgabeordner> [--memory 2048]; prueft Shell-Variable, Datei, Netzuhr und Bild nach dem Fortsetzen.
"""
import argparse, shutil, subprocess, sys, time
from pathlib import Path
import guest_test as gt
from desktop_shell import key, text, move, button

p = argparse.ArgumentParser()
p.add_argument("image"); p.add_argument("out"); p.add_argument("--memory", type=int, default=2048)
a = p.parse_args()
root = Path(__file__).resolve().parent.parent
a.smp, a.devices, a.cpu, a.highmem, a.accel, a.display, a.boot_timeout = 4, "utm", "neoverse-n2", "on", "tcg,thread=multi", "virtio-gpu-pci", 240
a.qemu, a.qemu_img = (str(root / ".tools/qemu" / n) for n in ("qemu-system-aarch64.exe", "qemu-img.exe"))
a.firmware = str(root / "work/utm-fw/edk2-new.fd")
out = Path(a.out).resolve(); shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
disk, vfd = out / "session.qcow2", out / "vars.fd"
subprocess.run([a.qemu_img, "create", "-q", "-f", "qcow2", "-F", "qcow2" if a.image.endswith("qcow2") else "raw",
                "-b", str(Path(a.image).resolve()), str(disk)], check=True)
shutil.copyfile(root / "work/utm-fw/edk2-arm-vars.fd", vfd)
bad = 0


def report(name, ok, detail=""):
    global bad
    bad += not ok
    print("PASS " if ok else "FAIL ", name, detail, flush=True)


def settle(g, seconds):
    end = time.time() + seconds
    while time.time() < end: g.pump()


g = gt.Guest(a, disk, vfd, out, "vorher")
try:
    print("Shell nach", g.wait_shell(240), "s"); settle(g, 60)
    for _ in range(2): text(g, "puretest1", True); key(g, "ret"); settle(g, 3)
    settle(g, 30)
    g.run("MERKER=noch-da; echo vorher > /tmp/m")
    text(g, "nano offen.txt", True); key(g, "ret"); settle(g, 4); text(g, "Satz vor dem Speichern", True); settle(g, 2)
    g.screenshot(out / "vorher.png")
    size = disk.stat().st_size; t = time.time(); g.q.settimeout(300)
    r = g.qmp("human-monitor-command", **{"command-line": "savevm suspend"})
    report("speichern", r.get("return") == "", f"{time.time() - t:.1f} s, {(disk.stat().st_size - size) >> 20} MB {r}")
    g.proc.kill(); g.proc.wait()
    settle_end = time.time() + 20  # Pause, damit die Uhr im Gast sichtbar nachgehen muesste
    while time.time() < settle_end: time.sleep(1)
    a.extra = ["-loadvm", "suspend"]
    g = gt.Guest(a, disk, vfd, out, "nachher")
    t = g.wait_shell(60); report("fortsetzen", True, f"Shell antwortet nach {t} s")
    g.screenshot(out / "nachher.png")
    seen, _ = g.run("echo $MERKER; cat /tmp/m"); report("zustand", "noch-da" in seen and "vorher" in seen)
    text(g, " und danach", True); key(g, "ctrl", "o"); settle(g, 1); key(g, "ret"); settle(g, 2); key(g, "ctrl", "x"); settle(g, 2)
    seen, _ = g.run("cat /Users/user/offen.txt"); report("editor", "Satz vor dem Speichern und danach" in seen, seen.strip()[-60:])
    g.screenshot(out / "ende.png")
    settle(g, 45 - min(45, time.time() - g.start))  # der Gast gleicht seine Uhr alle paar Sekunden ab
    seen, _ = g.run("date +%s; date +%Z"); now = [int(x) for x in seen.split() if x.isdigit() and len(x) == 10]
    off = round(now[-1] - time.time()) if now else None
    report("uhr", off is not None and abs(off) <= 6, f"Abweichung {off} s, Zeitzone {seen.split()[-1] if seen.split() else '?'}")
    for x, y in ((18, 13), (57, 187)):  # Systemmenue, Ausschalten
        move(g, x / 1280, y / 800); settle(g, 1); button(g, "left", True); button(g, "left", False); settle(g, 2)
    end = time.time() + 90
    while g.proc.poll() is None and time.time() < end: g.pump()
    code = g.proc.poll(); clean, d = gt.root_clean(a.qemu_img, disk, out / "sb.raw"); report("ausschalten", code == 0 and clean, f"QEMU-Exit={code}, {d}")
except Exception as e:
    report("abbruch", False, repr(e))
finally:
    if g.proc.poll() is None: g.proc.kill()
sys.exit(bool(bad))
