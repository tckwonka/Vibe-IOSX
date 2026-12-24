#!/usr/bin/env python3
"""Koppelt den Desktop-Gast in QEMU mit dem Austausch-Dienst der App und tauscht Dateien und Text in beide Richtungen.

exchange_guest_test.py <image.qcow2> <ausgabeordner> <austauschordner> <geheimnis> <port>
Der Dienst (scripts/exchange/main.swift) muss schon auf 127.0.0.1:<port> laufen.
"""
import os, shutil, subprocess, sys, types
from pathlib import Path
import guest_test as gt

image, out, box, token, port = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(), Path(sys.argv[3]), sys.argv[4], sys.argv[5]
root = Path(__file__).resolve().parent.parent
a = types.SimpleNamespace(smp=4, memory=2048, devices="utm", cpu="neoverse-n2", highmem="on", accel="tcg,thread=multi", display="virtio-gpu-pci",
                          boot_timeout=240, qemu=str(root / ".tools/qemu/qemu-system-aarch64.exe"), firmware=str(root / "work/utm-fw/edk2-new.fd"))
shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
subprocess.run([str(root / ".tools/qemu/qemu-img.exe"), "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", str(image), str(out / "s.qcow2")], check=True)
shutil.copyfile(root / "work/utm-fw/edk2-arm-vars.fd", out / "vars.fd")
bad = 0


def check(name, ok, detail=""):
    global bad
    bad += not ok
    print("PASS" if ok else "FAIL", name, "" if ok else detail, flush=True)


# Umlaute stehen als Oktalzahlen da, weil die Shell sie ueber die serielle Leitung nicht annimmt
g = gt.Guest(a, out / "s.qcow2", out / "vars.fd", out, "austausch")
try:
    g.wait_shell(240)
    seen, r = g.run(f"cd; curl -s http://10.0.2.2:{port}/{token}/setup | sh"); check("Koppeln", r == 0 and "Fertig" in seen, seen)
    seen, r = g.run("ls -l bin/iphone; . ./.zshrc; command -v iphone"); check("Befehl gefunden, nur fuer den Benutzer", r == 0 and "-rwx------" in seen, seen)
    blob = os.urandom(3_000_000); (box / "vom iPhone.bin").write_bytes(blob)
    seen, r = g.run("mkdir -p t && cd t && iphone holen && iphone holen 'vom iPhone.bin'"); check("Holen", r == 0 and "Geholt" in seen, seen)
    seen, r = g.run(r"z=$(printf 'zur\303\274ck.bin'); cp 'vom iPhone.bin' $z && iphone senden $z"); check("Senden", r == 0 and (box / "zurück.bin").exists() and (box / "zurück.bin").read_bytes() == blob, seen)
    seen, r = g.run("iphone holen 'vom iPhone.bin'"); check("Vorhandene Datei im Gast bleibt", r != 0 and "schon" in seen, seen)
    seen, r = g.run("iphone holen fehlt.txt; ls -A | wc -l"); check("Fehlende Datei hinterlaesst nichts", "Nicht geholt" in seen and " 2" in seen, seen)
    text = Path(str(box) + ".text")
    seen, r = g.run(r"iphone text $(printf 'Gr\303\274\303\237e') aus PureDarwin"); check("Text als Worte", r == 0 and text.read_text("utf-8") == "Grüße aus PureDarwin", seen)
    seen, r = g.run(r"printf 'a\nb \342\202\254' | iphone text"); check("Text aus Befehl", r == 0 and text.read_text("utf-8") == "a\nb €", seen)
    seen, r = g.run("sed -i.alt 's/" + token + "/falsch/' ~/bin/iphone; iphone text nein"); check("Falsches Geheimnis meldet Fehler", r != 0 and "koppeln" in seen and text.read_text("utf-8") == "a\nb €", seen)
    seen, r = g.run("ls /tmp | grep -c iphone"); check("Keine Reste in /tmp", "0" in seen.split(), seen)
finally:
    g.proc.kill()
print("FAIL" if bad else "PASS", "gesamt")
sys.exit(bool(bad))
