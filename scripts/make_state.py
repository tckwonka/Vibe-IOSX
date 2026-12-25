#!/usr/bin/env python3
"""Faehrt den Gast bis zum fertigen Schreibtisch hoch und sichert ihn so, wie UTM es beim Anhalten tut.

make_state.py <image.qcow2> <ausgabeordner> --qemu <ordner mit qemu-system-aarch64 und qemu-img> --firmware F --vars V
Der Zustand passt nur zur gleichen QEMU-Version und zu denselben Geraeten wie in der App. Ergebnis: session.qcow2 und vars.fd
mit dem Schnappschuss "suspend". Danach wird er zur Probe zweimal geladen.
"""
import argparse, os, re, shutil, subprocess, sys, time
from pathlib import Path
import guest_test as gt
from desktop_test import wait_desktop, wait_picture


def main():
    p = argparse.ArgumentParser()
    p.add_argument("image"); p.add_argument("out"); p.add_argument("--qemu", required=True, dest="tools")
    p.add_argument("--firmware", required=True); p.add_argument("--vars", required=True)
    a = p.parse_args()
    a.smp, a.memory, a.devices, a.cpu, a.highmem, a.accel, a.display, a.boot_timeout = 4, 2048, "utm", "neoverse-n2", "on", "tcg,thread=multi", "virtio-gpu-pci", 300
    exe = ".exe" if os.name == "nt" else ""
    a.qemu, qimg = (str(Path(a.tools) / (n + exe)) for n in ("qemu-system-aarch64", "qemu-img"))
    out = Path(a.out).resolve(); shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
    disk, vfd, base = out / "session.qcow2", out / "vars.fd", out / "puredarwin-base.qcow2"
    try: os.link(Path(a.image).resolve(), base)
    except OSError: shutil.copyfile(a.image, base)
    subprocess.run([qimg, "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", base.name, str(disk)], check=True, cwd=out)
    shutil.copyfile(a.vars, vfd)
    g = gt.Guest(a, disk, vfd, out, "kalt")
    try:
        print("Anmeldebild nach", *wait_picture(g, out, "kalt", 300), flush=True)
        # Ohne diese Marke verlangt PureDarwin beim ersten Start ein neues Passwort. Mit ihr meldet es das Konto "user" von selbst an.
        # Das Konto hat kein Passwort und darf ohnehin alles per sudo; den Zugang schuetzt die Sperre des iPhones.
        g.wait_shell(120); g.run("sudo touch /var/db/.AppleSetupDone; sync", 60)
        g.send("sudo shutdown -h"); end = time.time() + 120
        while g.proc.poll() is None and time.time() < end: g.pump()
        if g.proc.poll() != 0: raise SystemExit("FAIL Gast faehrt nicht herunter")
        g = gt.Guest(a, disk, vfd, out, "schreibtisch")
        print("Schreibtisch nach", *wait_desktop(g, out, "schreibtisch", 500), flush=True)
        end = time.time() + 30  # der Gast raeumt nach dem Start noch auf
        while time.time() < end: g.pump()
        # Beim ersten Start erzeugt der Gast SSH-Schluessel. Die duerfen nicht bei allen gleich sein: Dienst beenden, Schluessel
        # loeschen. Beim naechsten normalen Start entstehen eigene. Von aussen ist der Dienst in der App ohnehin nicht erreichbar.
        g.wait_shell(120)
        seen, rc = g.run("sudo sh -c 'launchctl unload /System/Library/LaunchDaemons/org.puredarwin.sshd.plist; pkill sshd; pkill ssh-keygen; sleep 3;"
                         " rm -f /etc/ssh/ssh_host_*'; ps ax | grep -c '[s]sh'; ls /etc/ssh; sync", 120)
        left = [x for x in seen.split() if x.startswith("ssh_host")]
        if left or not re.search(r"(?m)^\s*0\s*$", seen): raise SystemExit(f"FAIL SSH-Schluessel: {seen}")
        seen, _ = g.run("rm -f ~/.zsh_history ~/.sh_history; sync; clear", 60)
        # Freien Speicher mit Nullen fuellen: Leere Seiten sichert QEMU fast ohne Platz, das macht Download und Laden kleiner
        seen, _ = g.run("vm_stat | grep free", 60)
        free = int(re.findall(r"Pages free:\s*(\d+)", seen)[-1]) >> 6  # Seiten zu 16 KiB in MB
        seen, rc = g.run(f"dd if=/dev/zero of=/dev/null bs={free * 85 // 100}m count=1; sync; clear", 300)
        print(f"{free} MB frei, genullt: {rc == 0}", flush=True)
        g.q.settimeout(600)
        r = g.qmp("human-monitor-command", **{"command-line": "savevm suspend"})
        if r.get("return") != "": raise SystemExit(f"FAIL Sichern: {r}")
        try: g.qmp("quit")
        except (OSError, ValueError): pass  # QEMU ist manchmal schneller weg als seine Antwort
        g.proc.wait(60)
        print("Zustand", vfd.stat().st_size >> 20, "MB, Sitzung", disk.stat().st_size >> 20, "MB", flush=True)
        rand = []
        for i in (1, 2):
            a.extra = ["-loadvm", "suspend"]
            copies = [out / f"probe{i}-{f.name}" for f in (disk, vfd)]
            for f, c in zip((disk, vfd), copies): shutil.copyfile(f, c)
            g = gt.Guest(a, *copies, out, f"probe{i}")
            print(f"PASS Laden {i}: Bild nach", *wait_desktop(g, out, f"probe{i}", 60), flush=True)
            g.wait_shell(120); seen, _ = g.run("(unsetopt multibyte; s=$(head -c 32 /dev/urandom); for ((i=1;i<=$#s;i++)) printf %02x \"'$s[i]\"; echo)", 60)
            rand.append(re.findall(r"(?m)^\s*([0-9a-f]{40,})\s*$", seen)[-1])
            g.proc.kill(); g.proc.wait()
            for c in copies: c.unlink()
        # gleicher Zustand, aber die Zufallszahlen muessen nach dem Laden auseinanderlaufen
        if rand[0] == rand[1]: raise SystemExit("FAIL Zufallszahlen sind nach dem Laden gleich")
        print("PASS Zufallszahlen verschieden", flush=True)
    finally:
        if g.proc.poll() is None: g.proc.kill()


if __name__ == "__main__":
    main()
