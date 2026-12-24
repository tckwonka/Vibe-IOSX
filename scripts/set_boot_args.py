#!/usr/bin/env python3
"""Ersetzt boot-args.txt auf der EFI-Partition eines PureDarwin-Rohimages (braucht mtools, laeuft unter Linux/WSL).

Aufruf: set_boot_args.py <image> [name=wert ...] [-flag ...] [--drop name ...]
"""
import os, struct, subprocess, sys

img, args = sys.argv[1], sys.argv[2:]
drop = []
if "--drop" in args:
    i = args.index("--drop"); drop = args[i + 1:]; args = args[:i]
with open(img, "rb") as f:
    f.seek(512); h = f.read(92)
    assert h[:8] == b"EFI PART", "kein GPT mit 512-Byte-Bloecken"
    lba, n, size = struct.unpack("<QII", h[72:88])
    f.seek(lba * 512); table = f.read(n * size)
esp = next(struct.unpack("<Q", table[i + 32:i + 40])[0] for i in range(0, len(table), size)
           if table[i:i + 16] == bytes.fromhex("28732ac11ff8d211ba4b00a0c93ec93b"))
dev, env = f"{img}@@{esp * 512}", {**os.environ, "MTOOLS_SKIP_CHECK": "1"}
path = "::/EFI/BOOT/boot-args.txt"
old = subprocess.run(["mtype", "-i", dev, path], check=True, capture_output=True, text=True, env=env).stdout
key = lambda x: x.split("=")[0]
gone = {key(x) for x in args} | set(drop)
new = " ".join([x for x in old.split() if key(x) not in gone] + args)
subprocess.run(["mcopy", "-o", "-i", dev, "-", path], input=new, check=True, text=True, env=env)
print("alt:", old); print("neu:", new)
