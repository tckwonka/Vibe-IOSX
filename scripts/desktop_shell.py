#!/usr/bin/env python3
"""Startet ein Desktop-Image und nimmt Befehle aus einer Datei entgegen (Bild, Tasten, Maus, serielle Shell).

desktop_shell.py <image> <ausgabeordner> [guest_test-Optionen]; danach Zeilen an <ausgabeordner>/cmd anhaengen:
  shot name | type text | key ret | key ctrl-c | move x y (0..1) | click [right] | drag x1 y1 x2 y2 | wheel up|down | sh befehl | halt | quit
"""
import re, argparse, shutil, subprocess, sys, time
from pathlib import Path
import guest_test as gt

KEYS = {" ": "spc", "\n": "ret", "-": "minus", "=": "equal", ".": "dot", ",": "comma", "/": "slash", ";": "semicolon",
        "'": "apostrophe", "`": "grave_accent", "[": "bracket_left", "]": "bracket_right", "\\": "backslash"}
SHIFT = dict(zip('!@#$%^&*()_+{}|:"<>?~', "1234567890-=[]\\;',./`"))


def key(g, *codes):
    for down in (True, False):
        g.qmp("input-send-event", events=[{"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": c}}}
                                          for c in (codes if down else codes[::-1])])
        time.sleep(0.04)


def german_table():
    """Die Tabelle der iPhone-App: Zeichen -> (Umschalt, Option, PS/2-Code)."""
    src = (Path(__file__).resolve().parent.parent / "ios/overlay/Platform/Shared/PDGermanKeys.h").read_text("utf-8")
    table = {}
    for c, mod, code in re.findall(r'\{"((?:\\.|[^"\\])+)", PD(\w+), (0x[0-9A-F]+)\}', src):
        c = {"\\t": "\t", "\\n": "\n", '\\"': '"', "\\\\": "\\"}.get(c, c)
        table[c] = ("Shift" in mod, "Option" in mod, int(code, 16))
    return table


GERMAN = german_table()


def codes(g, *seq):
    """Drueckt Tasten ueber ihren PS/2-Code, so wie es die App ueber SPICE tut."""
    for down in (True, False):
        g.qmp("input-send-event", events=[{"type": "key", "data": {"down": down, "key": {"type": "number", "data": c}}}
                                          for c in (seq if down else seq[::-1])])
        time.sleep(0.05)


def text(g, s, german=False):
    for c in s:
        mod = []
        if german and c.lower() in GERMAN:
            shift, option, code = GERMAN[c.lower()]
            codes(g, *([0x2A] if shift or c != c.lower() else []), *([0xB8] if option else []), code)
            continue
        if c in SHIFT:
            c, mod = SHIFT[c], ["shift"]
        elif c.isupper():
            c, mod = c.lower(), ["shift"]
        key(g, *mod, KEYS.get(c, c))


def move(g, x, y):
    g.qmp("input-send-event", events=[{"type": "abs", "data": {"axis": a, "value": int(v * 32767)}} for a, v in (("x", x), ("y", y))])
    time.sleep(0.05)


def button(g, name, down):
    g.qmp("input-send-event", events=[{"type": "btn", "data": {"down": down, "button": name}}])
    time.sleep(0.08)


def handle(g, out, line):
    op, _, rest = line.partition(" ")
    if op == "shot":
        g.screenshot(out / f"{rest}.png")
    elif op == "type":
        text(g, rest)
    elif op == "typede":
        text(g, rest, True)
    elif op == "key":
        key(g, *rest.split("-"))
    elif op == "move":
        move(g, *map(float, rest.split()))
    elif op == "click":
        b = rest or "left"
        button(g, b, True); button(g, b, False)
    elif op in ("down", "up"):
        button(g, "left", op == "down")
    elif op == "drag":
        x1, y1, x2, y2 = map(float, rest.split())
        move(g, x1, y1); button(g, "left", True)
        for i in range(1, 11):
            move(g, x1 + (x2 - x1) * i / 10, y1 + (y2 - y1) * i / 10)
        button(g, "left", False)
    elif op == "wheel":
        button(g, f"wheel-{rest}", True); button(g, f"wheel-{rest}", False)
    elif op == "sh":
        t, rc = g.run(rest)
        print(t.strip()[-4000:], f"[exit {rc}]")
    elif op == "sleep":
        time.sleep(float(rest))
    elif op == "halt":
        print("QEMU-Exit", g.halt())
    elif op == "quit":
        g.proc.kill()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("image"); p.add_argument("out")
    p.add_argument("--session", help="vorhandene Sitzung weiterverwenden")
    p.add_argument("--smp", type=int, default=4); p.add_argument("--memory", type=int, default=2048)
    p.add_argument("--devices", default="utm"); p.add_argument("--highmem", default="on"); p.add_argument("--display", default="virtio-gpu-pci")
    p.add_argument("--accel", default="tcg,thread=multi"); p.add_argument("--cpu", default="neoverse-n2")
    a = p.parse_args()
    root = Path(__file__).resolve().parent.parent
    a.qemu, a.qemu_img = (str(root / ".tools/qemu" / n) for n in ("qemu-system-aarch64.exe", "qemu-img.exe"))
    a.firmware, a.boot_timeout = str(root / ".tools/qemu/share/edk2-aarch64-code.fd"), 400
    out = Path(a.out).resolve(); out.mkdir(parents=True, exist_ok=True)
    disk, vfd = Path(a.session).resolve() if a.session else out / "session.qcow2", out / "vars.fd"
    if not a.session:
        fmt = "qcow2" if a.image.endswith("qcow2") else "raw"
        subprocess.run([a.qemu_img, "create", "-q", "-f", "qcow2", "-F", fmt, "-b", str(Path(a.image).resolve()), str(disk)], check=True)
    shutil.copyfile(root / "work/utm-fw/edk2-arm-vars.fd", vfd)
    cmd = out / "cmd"; cmd.write_text("")
    g, pos = gt.Guest(a, disk, vfd, out, "boot"), 0
    while g.proc.poll() is None:
        g.pump()
        lines = cmd.read_text("utf-8")
        while "\n" in lines[pos:] and g.proc.poll() is None:
            line, _, _ = lines[pos:].partition("\n"); pos += len(line) + 1
            print(f"[{time.time() - g.start:.1f}] {line}", flush=True)
            try:
                handle(g, out, line)
            except Exception as e:
                print("FEHLER", type(e).__name__, e, flush=True)
    print("beendet, Exit", g.proc.returncode)


if __name__ == "__main__":
    main()
