#!/usr/bin/env python3
"""Stichproben des Programmzaehlers waehrend eines Befehls im Gast; zeigt, wo die Zeit bleibt.
profile_guest.py <image> <ausgabeordner> <befehl> [--samples 400]; Kernadressen danach mit den Symbolen des Kernels aufloesen."""
import argparse, collections, json, re, shutil, subprocess, sys, threading, time
from pathlib import Path
import guest_test as gt

root = Path(__file__).resolve().parent.parent
p = argparse.ArgumentParser(); p.add_argument("image"); p.add_argument("out"); p.add_argument("cmd"); p.add_argument("--samples", type=int, default=400)
a = p.parse_args()
a.qemu, a.qemu_img = str(root / ".tools/qemu/qemu-system-aarch64.exe"), str(root / ".tools/qemu/qemu-img.exe")
a.firmware = str(root / "work/utm-fw/edk2-new.fd")
a.devices, a.cpu, a.highmem, a.accel, a.boot_timeout, a.smp, a.memory = "utm", "neoverse-n2", "on", "tcg,thread=multi", 240, 1, 2048
out = Path(a.out).resolve(); shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
disk = out / "s.qcow2"; vfd = out / "vars.fd"; shutil.copyfile(root / "work/utm-fw/edk2-arm-vars.fd", vfd)
subprocess.run([a.qemu_img, "create", "-q", "-f", "qcow2", "-F", "raw", "-b", str(Path(a.image).resolve()), str(disk)], check=True)
g = gt.Guest(a, disk, vfd, out, "boot"); g.wait_shell(240)
t = time.time(); g.send(a.cmd)
hits = []
for _ in range(a.samples):
    r = g.qmp("human-monitor-command", **{"command-line": "info registers"})
    text = r if isinstance(r, str) else json.dumps(r)
    hits.append((re.search(r"PC=([0-9a-f]+)", text).group(1), re.search(r"X30=([0-9a-f]+)", text).group(1), re.search(r"EL(\d)", text).group(1)))
    time.sleep(0.01)
print("Dauer", round(time.time() - t, 1), "s"); g.proc.kill()
(out / "pcs.json").write_text(json.dumps(hits)); print(collections.Counter(h[2] for h in hits))
for (pc, lr), n in collections.Counter((h[0], h[1]) for h in hits).most_common(25): print(n, pc, lr)
