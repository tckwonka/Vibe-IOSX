#!/usr/bin/env python3
"""Haengt den Zustand aus make_state.py gepackt an das Image und traegt das Ergebnis als neues Profil in die App ein.

pack_state.py <image.qcow2> <zustandsordner> --from <profil-id> --id <neue-id> --version "2026.12.1 (3)" --out <ordner>
QEMU liest das Image weiter ganz normal, weil Daten hinter dem Ende eines qcow2 nicht stoeren.
"""
import argparse, hashlib, json, lzma, shutil
from pathlib import Path

RES = Path(__file__).resolve().parent.parent / "ios/overlay/Platform/iOS/PureDarwin/PureDarwinData"
p = argparse.ArgumentParser()
p.add_argument("image"); p.add_argument("state"); p.add_argument("--from", dest="source", required=True)
p.add_argument("--id", required=True); p.add_argument("--version", required=True); p.add_argument("--out", required=True)
a = p.parse_args()
listing = RES / "guest-profiles.json"; profiles = json.loads(listing.read_text("utf-8"))
old = next(x for x in profiles if x["id"] == a.source)
if Path(a.image).stat().st_size != old["size"]: raise SystemExit("Image gehoert nicht zu diesem Profil")
target = Path(a.out) / f"{a.id}.qcow2"; shutil.copyfile(a.image, target); parts = []
with open(target, "ab") as f:
    for name, file in (("efi_vars.fd", "vars.fd"), ("puredarwin-session.qcow2", "session.qcow2")):
        # ein Block, CRC32: das liest auch Apples Compression-Bibliothek
        z, offset, n = lzma.LZMACompressor(check=lzma.CHECK_CRC32, preset=6), f.tell(), 0
        with open(Path(a.state) / file, "rb") as s:
            while b := s.read(1 << 22): n += len(b); f.write(z.compress(b))
        f.write(z.flush()); parts.append({"name": name, "offset": offset, "size": f.tell() - offset, "unpackedSize": n})
with open(target, "rb") as f: digest = hashlib.file_digest(f, "sha256").hexdigest()
with open(a.image, "rb") as f:
    if hashlib.file_digest(f, "sha256").hexdigest() != old["sha256"]: raise SystemExit("Pruefsumme des Images stimmt nicht")
new = {**old, "id": a.id, "version": a.version, "fileName": target.name, "sha256": digest, "size": target.stat().st_size, "state": parts}
listing.write_text(json.dumps([new] + [x for x in profiles if x["id"] != a.id], indent=2, ensure_ascii=False) + "\n", "utf-8", newline="\n")
print(json.dumps(new, indent=2, ensure_ascii=False))
