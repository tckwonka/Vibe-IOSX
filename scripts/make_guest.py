#!/usr/bin/env python3
"""Macht aus einem PureDarwin-Rohimage das Paket fuer die iPhone-App.

Ergebnis: <out>/<id>.qcow2 (komprimiert, wird auf das iPhone kopiert) sowie in der App
session-<id>.qcow2 (leeres Overlay), config-<id>.plist und der Eintrag in guest-profiles.json.
"""
import argparse, hashlib, json, plistlib, shutil, subprocess, sys, uuid
from pathlib import Path

BASE = "puredarwin-base.qcow2"          # Namen wie in PureDarwinInstaller
SESSION = "puredarwin-session.qcow2"
RES = Path(__file__).resolve().parent.parent / "ios/overlay/Platform/iOS/PureDarwin/PureDarwinData"


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while b := f.read(1 << 22):
            h.update(b)
    return h.hexdigest()


def config(name, notes, cpus, memory, display):
    return {
        "Backend": "QEMU", "ConfigurationVersion": 4,
        "Information": {"Name": "PureDarwin", "IconCustom": False, "Notes": notes,
                        "UUID": str(uuid.uuid5(uuid.NAMESPACE_URL, "https://puredarwin.org/" + name)).upper()},
        "System": {"Architecture": "aarch64", "Target": "virt", "CPU": "neoverse-n2", "CPUFlagsAdd": [],
                   "CPUFlagsRemove": [], "CPUCount": cpus, "ForceMulticore": True,
                   "MemorySize": memory, "JITCacheSize": 0},
        "QEMU": {"DebugLog": False, "UEFIBoot": True, "RNGDevice": True, "BalloonDevice": False,
                 "TPMDevice": False, "Hypervisor": False, "TSO": False, "RTCLocalTime": False,
                 "PS2Controller": False, "MachinePropertyOverride": "virtualization=off",
                 "AdditionalArguments": []},
        "Input": {"UsbBusSupport": "3.0", "UsbSharing": False, "MaximumUsbShare": 0},
        "Sharing": {"DirectoryShareMode": "None", "DirectoryShareReadOnly": True, "ClipboardSharing": False},
        "Display": [{"Hardware": display, "DynamicResolution": False, "UpscalingFilter": "Linear",
                     "DownscalingFilter": "Linear", "NativeResolution": False}],
        "Drive": [{"ImageName": SESSION, "ImageType": "Disk", "Interface": "VirtIO", "InterfaceVersion": 1,
                   "Identifier": "PDSESSION", "ReadOnly": False}],
        "Network": [{"Mode": "Emulated", "Hardware": "virtio-net-pci", "MacAddress": "52:54:00:50:44:01",
                     "IsolateFromHost": False, "PortForward": []}],
        "Serial": [{"Mode": "Terminal", "Target": "Auto",
                    "Terminal": {"Font": "Menlo", "FontSize": 12, "CursorBlink": True}}],
        "Sound": [],
    }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--image", required=True); p.add_argument("--sha256", required=True)
    p.add_argument("--id", required=True); p.add_argument("--name", required=True)
    p.add_argument("--version", required=True); p.add_argument("--out", required=True)
    p.add_argument("--cpus", type=int, default=4); p.add_argument("--memory", type=int, default=2048)
    # virtio-gpu-pci: Desktop mit 1280x800, zeigt aber keine Bootkonsole. ramfb: Textkonsole der Firmware und des Kernels
    p.add_argument("--display", default="virtio-gpu-pci", choices=["virtio-gpu-pci", "ramfb"])
    p.add_argument("--qemu-img", default="qemu-img")
    a = p.parse_args()
    a.qemu_img = str(Path(shutil.which(a.qemu_img) or a.qemu_img).resolve())
    src, out = Path(a.image).resolve(), Path(a.out).resolve()
    if sha256(src) != a.sha256.lower():
        sys.exit("Pruefsumme des Rohimages stimmt nicht")
    out.mkdir(parents=True, exist_ok=True); RES.mkdir(parents=True, exist_ok=True)
    base = out / f"{a.id}.qcow2"
    subprocess.run([a.qemu_img, "convert", "-f", "raw", "-O", "qcow2", "-c", str(src), str(base)], check=True)
    subprocess.run([a.qemu_img, "compare", "-f", "raw", "-F", "qcow2", str(src), str(base)], check=True)
    size = json.loads(subprocess.run([a.qemu_img, "info", "--output=json", str(base)], check=True,
                                     capture_output=True, text=True).stdout)["virtual-size"]
    # -u: die Basis liegt erst auf dem iPhone unter diesem relativen Namen daneben
    session = RES / f"session-{a.id}.qcow2"
    subprocess.run([a.qemu_img, "create", "-q", "-u", "-f", "qcow2", "-F", "qcow2", "-b", BASE,
                    str(session), str(size)], check=True)
    (RES / f"config-{a.id}.plist").write_bytes(plistlib.dumps(config(a.id, f"{a.name} {a.version}", a.cpus, a.memory, a.display)))
    listing = RES / "guest-profiles.json"
    profiles = [x for x in (json.loads(listing.read_text("utf-8")) if listing.exists() else []) if x["id"] != a.id]
    profiles.append({"id": a.id, "name": a.name, "version": a.version, "fileName": base.name,
                     "sha256": sha256(base), "size": base.stat().st_size, "rawSha256": a.sha256.lower(),
                     "sessionTemplate": session.name, "configTemplate": f"config-{a.id}.plist"})
    listing.write_text(json.dumps(profiles, indent=2, ensure_ascii=False) + "\n", "utf-8", newline="\n")
    print(json.dumps(profiles[-1], indent=2, ensure_ascii=False))


main()
