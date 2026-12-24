#!/usr/bin/env python3
"""Serieller PureDarwin-ARM64-Gasttest mit QEMU (nur Standardbibliothek).

Startet eine beschreibbare Overlay-Kopie, prueft eine berechnete Shell-Antwort,
schreibt eine Datei, faehrt herunter, startet dieselbe Kopie neu und prueft die Datei.
Exitcode 0 nur, wenn alle Pflichtpruefungen PASS sind.
"""
import argparse, hashlib, json, os, random, re, shutil, socket, struct, subprocess, sys, time
from pathlib import Path

ANSI = re.compile(rb"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07]*\x07|\x1b[=>]|\r")


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def connect(port, proc, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        if proc.poll() is not None:
            raise RuntimeError(f"QEMU beendet, Exitcode {proc.returncode}")
        try:
            return socket.create_connection(("127.0.0.1", port), 1)
        except OSError:
            time.sleep(0.2)
    raise TimeoutError("QEMU-Port nicht erreichbar")


class Guest:
    def __init__(self, a, disk, vars_fd, out, tag):
        self.log = open(out / f"serial-{tag}.log", "wb")
        self.times = open(out / f"zeiten-{tag}.log", "wb")
        sp, qp = free_port(), free_port()
        serial = f"tcp:127.0.0.1:{sp},server=on,wait=on"
        qmp = f"tcp:127.0.0.1:{qp},server=on,wait=off"
        if a.devices == "utm":
            # Geraete und Reihenfolge wie UTM 5.0.9-2 sie erzeugt (UTMQemuConfiguration+Arguments.swift), nur ohne SPICE.
            # Die Reihenfolge bestimmt die PCI-Plaetze, und ein gespeicherter Zustand passt nur zu denselben Plaetzen.
            self.cmd = [
                a.qemu, "-nodefaults", "-vga", "none",
                "-device", "virtio-net-pci,mac=52:54:00:50:44:01,netdev=net0", "-netdev", "user,id=net0",
                "-device", getattr(a, "display", "virtio-gpu-pci"), "-cpu", a.cpu,
                "-smp", f"cpus={a.smp},sockets=1,cores={a.smp},threads=1",
                "-machine", f"virt,virtualization=off,highmem={a.highmem},gic-version=3",
                "-accel", a.accel,
                "-drive", f"if=pflash,format=raw,unit=0,file.filename={a.firmware},file.locking=off,readonly=on",
                "-drive", f"if=pflash,unit=1,file.filename={vars_fd}", "-m", str(a.memory),
                "-audio", "none",
                "-device", "nec-usb-xhci,id=usb-bus", "-device", "usb-tablet,bus=usb-bus.0",
                "-device", "usb-mouse,bus=usb-bus.0", "-device", "usb-kbd,bus=usb-bus.0",
                "-device", "virtio-blk-pci,drive=root,serial=PDSESSION,bootindex=0",
                "-drive", f"if=none,media=disk,id=root,file.filename={disk},discard=unmap,detect-zeroes=unmap",
                "-device", "virtio-serial", "-device", "virtserialport,chardev=qga,name=org.qemu.guest_agent.0", "-chardev", "null,id=qga",
                "-device", "virtio-rng-pci",
                "-display", "none", "-no-reboot", "-serial", serial, "-qmp", qmp,
            ] + getattr(a, "extra", [])
        else:
            self.cmd = [
                a.qemu, "-machine", f"virt,gic-version=3,highmem={a.highmem}", "-cpu", a.cpu,
                "-accel", a.accel, "-smp", str(a.smp), "-m", str(a.memory),
                "-boot", "order=c,strict=on",
                "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={a.firmware}",
                "-drive", f"if=pflash,format=raw,unit=1,file={vars_fd}",
                "-drive", f"id=root,if=none,format=qcow2,file={disk}",
                "-device", "virtio-blk-pci,drive=root,bootindex=1", "-device", "ramfb",
                "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,romfile=",
                "-device", "qemu-xhci", "-device", "usb-kbd", "-device", "usb-tablet",
                "-display", "none", "-no-reboot", "-serial", serial, "-qmp", qmp,
            ]
        self.err = open(out / f"qemu-{tag}.log", "wb")
        self.start = time.time()
        self.proc = subprocess.Popen(self.cmd, stdout=self.err, stderr=self.err)
        try:
            self.ser = connect(sp, self.proc)
            self.ser.settimeout(0.5)
            self.q = connect(qp, self.proc)
            self.q.settimeout(30)
            self.qf = self.q.makefile("rwb")
            self.qf.readline()
            self.qmp("qmp_capabilities")
        except Exception:
            self.proc.kill()
            raise
        self.buf = b""
        self.patience = max(60, a.boot_timeout / 4)

    def qmp(self, name, **args):
        self.qf.write(json.dumps({"execute": name, "arguments": args}).encode() + b"\n")
        self.qf.flush()
        while True:
            r = json.loads(self.qf.readline())
            if "return" in r or "error" in r:
                return r

    def pump(self):
        try:
            d = self.ser.recv(65536)
        except socket.timeout:
            return
        except OSError:
            d = b""
        if d:
            self.log.write(d)
            self.times.write(b"[%7.2f] " % (time.time() - self.start) + d.replace(b"\n", b"\n[%7.2f] " % (time.time() - self.start)))
            self.times.flush()
            self.log.flush()
            self.buf = ANSI.sub(b"", self.buf + d)
        else:
            time.sleep(0.2)

    def expect(self, pattern, timeout):
        rx, end = re.compile(pattern), time.time() + timeout
        while True:
            m = rx.search(self.buf)
            if m:
                self.buf = self.buf[m.end():]
                return m
            if time.time() > end:
                raise TimeoutError(f"Zeitlimit {timeout}s, erwartet {pattern!r}")
            if self.proc.poll() is not None:
                raise RuntimeError(f"QEMU beendet, Exitcode {self.proc.returncode}")
            self.pump()

    def send(self, line):
        for c in line.encode() + b"\r":
            self.ser.sendall(bytes([c]))
            time.sleep(0.01)

    def run(self, command, timeout=None):
        """Fuehrt command aus. Die Marke ist im Echo zerlegt und kann nicht vom Echo stammen."""
        n = random.randrange(10**6, 10**7)
        self.send(f"{command}; echo EN''D{n}:$?")
        head = re.compile(rb"(?s)(.*?)EN" + rb"D%d:(\d+)" % n)
        m = self.expect(head.pattern, timeout or self.patience)
        return m.group(1).decode("utf-8", "replace"), int(m.group(2))

    def wait_shell(self, timeout):
        """Fragt wiederholt; auch eine spaete Antwort auf eine fruehere Frage zaehlt."""
        end, answers = time.time() + timeout, []
        while time.time() < end:
            a, b = random.randrange(1000, 9999), random.randrange(1000, 9999)
            answers.append(b"CALC=%d=" % (a * b))
            self.send(f"echo CALC=$(({a}*{b}))=")
            try:
                self.expect(b"|".join(answers), 8)
                return round(time.time() - self.start, 1)
            except TimeoutError:
                pass
        raise TimeoutError(f"keine nutzbare Shell nach {timeout}s")

    def screenshot(self, path):
        return "return" in self.qmp("screendump", filename=str(path), format="png")

    def halt(self):
        """PureDarwins shutdown kennt nur -h/-P/-r, kein "now". Danach muss QEMU selbst enden."""
        self.send("shutdown -h")
        end = time.time() + self.patience
        while time.time() < end and self.proc.poll() is None:
            self.pump()
        for _ in range(5):
            self.pump()
        rc = self.proc.poll()
        if rc is None:
            self.proc.kill()
            self.proc.wait()
        return rc


def root_clean(qemu_img, disk, tmp):
    """Liest den ext4-Superblock der Root-Partition: sauber ausgehaengt und kein offenes Journal?"""
    def read(sector, count):
        subprocess.run([qemu_img, "dd", "-f", "qcow2", "-O", "raw", f"if={disk}", f"of={tmp}", "bs=512",
                        f"skip={sector}", f"count={sector + count}"], check=True, capture_output=True)
        data = tmp.read_bytes()
        tmp.unlink()
        return data
    gpt = read(1, 40)
    for i in range(512, 512 + 128 * 16, 128):
        lba = struct.unpack("<Q", gpt[i + 32:i + 40])[0]
        if lba:
            sb = read(lba + 2, 2)
            if len(sb) >= 100 and sb[56:58] == b"\x53\xef":
                state, incompat = struct.unpack("<H", sb[58:60])[0], struct.unpack("<I", sb[96:100])[0]
                return state == 1 and not incompat & 4, f"ext4 state={state} journal_offen={bool(incompat & 4)}"
    return False, "keine ext4-Partition gefunden"


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while b := f.read(1 << 22):
            h.update(b)
    return h.hexdigest()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--image", required=True)
    p.add_argument("--sha256", required=True, help="erwarteter Hash des entpackten Images")
    p.add_argument("--qemu", default="qemu-system-aarch64")
    p.add_argument("--qemu-img", default="qemu-img")
    p.add_argument("--firmware", required=True)
    p.add_argument("--vars", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--cpu", default="neoverse-n2")
    p.add_argument("--accel", default="tcg,thread=multi")
    p.add_argument("--devices", default="reference", choices=["reference", "utm"])
    p.add_argument("--highmem", default="on", choices=["on", "off"])
    p.add_argument("--smp", type=int, default=4)
    p.add_argument("--memory", type=int, default=4096)
    p.add_argument("--bench", action="store_true", help="misst Rechenzeit und Programmstarts im Gast")
    p.add_argument("--boot-timeout", type=int, default=300)
    a = p.parse_args()
    for k in ("qemu", "qemu_img", "firmware", "vars"):
        v = getattr(a, k)
        setattr(a, k, str(Path(shutil.which(v) or v).resolve()))
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=False)
    res, g = {}, None

    def rec(name, ok, detail=""):
        res[name] = {"status": "PASS" if ok else "FAIL", "detail": str(detail)}
        print(f"{res[name]['status']:5} {name}: {detail}", flush=True)

    names = ["image_hash", "boot1_shell", "kernel_arch", "file_write", "shutdown1",
             "boot2_shell", "file_persists", "shutdown2"]
    try:
        image = Path(a.image).resolve()
        h = sha256(image)
        rec("image_hash", h == a.sha256.lower(), h)
        if h != a.sha256.lower():
            return 1
        disk, vfd = out / "session.qcow2", out / "vars.fd"
        subprocess.run([a.qemu_img, "create", "-q", "-f", "qcow2", "-F", "raw", "-b", str(image), str(disk)], check=True)
        shutil.copyfile(a.vars, vfd)
        ver = subprocess.run([a.qemu, "--version"], capture_output=True, text=True).stdout.splitlines()[0]

        def shutdown(name):
            rc = g.halt()
            clean, detail = root_clean(a.qemu_img, disk, out / "sb.tmp")
            rec(name, rc == 0 and clean, f"QEMU-Exit={rc}, {detail}")
        token = f"{random.randrange(16**12):012x}"

        g = Guest(a, disk, vfd, out, "boot1")
        (out / "manifest.json").write_text(json.dumps({
            "image": image.name, "image_sha256": h, "qemu": ver,
            "firmware_sha256": sha256(a.firmware), "vars_template_sha256": sha256(a.vars),
            "command": g.cmd}, indent=2), encoding="utf-8")
        rec("boot1_shell", True, f"{g.wait_shell(a.boot_timeout)} s")
        t, _ = g.run("uname -a; uname -m")
        rec("kernel_arch", "Darwin" in t and "arm64" in t, " | ".join(t.split("\n")[-3:]).strip())
        g.screenshot(out / "boot1.png")
        t, rc = g.run(f"mkdir -p /var/root; echo {token} > /var/root/pdphone-test && sync && cat /var/root/pdphone-test")
        rec("file_write", rc == 0, f"exit {rc}")
        if a.bench:
            for name, cmd in (("zsh_100k", "i=0; while (( i < 100000 )); do (( i++ )); done"),
                              ("fork_50", "i=0; while (( i < 50 )); do /bin/cat /dev/null; (( i++ )); done")):
                t0 = time.time()
                _, rc = g.run(cmd, a.boot_timeout)
                print(f"MESSUNG {name}: {time.time() - t0:.2f} s, exit {rc}", flush=True)
        shutdown("shutdown1")

        g = Guest(a, disk, vfd, out, "boot2")
        rec("boot2_shell", True, f"{g.wait_shell(a.boot_timeout)} s")
        t, rc = g.run("cat /var/root/pdphone-test")
        rec("file_persists", rc == 0 and token in t, f"exit {rc}")
        shutdown("shutdown2")
    except Exception as e:
        nxt = next((n for n in names if n not in res), "unexpected")
        rec(nxt, False, f"{type(e).__name__}: {e}")
        if g and g.proc.poll() is None:
            g.screenshot(out / "failure.png")
    finally:
        if g and g.proc.poll() is None:
            g.proc.kill()
        for n in names:
            res.setdefault(n, {"status": "SKIPPED", "detail": "vorherige Pruefung fehlgeschlagen"})
        (out / "result.json").write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
    return 0 if all(r["status"] == "PASS" for r in res.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
