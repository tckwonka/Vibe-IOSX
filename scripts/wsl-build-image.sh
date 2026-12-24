#!/bin/bash
# Baut ein PureDarwin-Image und legt Image, Hash und Herkunft im Zielordner ab.
# Aufruf: wsl-build-image.sh <flake-ziel> <zielordner>
set -euo pipefail
T=$1; OUT=$2; cd /root/PureDarwin
nix build ".#$T" -o "/root/result-$T" --max-jobs 6 --cores 4 --keep-going --print-build-logs
IMG=$(find -L "/root/result-$T" -name '*.img' | head -1); [ -f "$IMG" ]
mkdir -p "$OUT"; N=$(basename "$IMG")
cp --sparse=always "$IMG" "$OUT/$N"; chmod u+w "$OUT/$N"
( cd "$OUT"; sha256sum "$N" > "$N.sha256"; printf '{"target":"%s","rev":"%s","store":"%s"}\n' "$T" "$(git -C /root/PureDarwin rev-parse HEAD)" "$(readlink -f "$IMG")" > "$N.source.json" )
ls -la "$OUT"; cat "$OUT/$N.sha256"
