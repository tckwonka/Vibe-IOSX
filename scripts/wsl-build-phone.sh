#!/bin/bash
# Baut das Desktop-Image fuer das iPhone. Aufruf: wsl-build-phone.sh <zielordner>
set -euo pipefail
OUT=$1; HERE=$(cd "$(dirname "$0")" && pwd); cd /root/PureDarwin
echo "import $HERE/phone-image.nix { flake = \"git+file:///root/PureDarwin?submodules=1\"; }" > /tmp/phone.nix
nix build --impure -f /tmp/phone.nix -o /root/result-phone --max-jobs 6 --cores 4
IMG=$(find -L /root/result-phone -name '*.img' | head -1); mkdir -p "$OUT"
cp --sparse=always "$IMG" "$OUT/puredarwin-phone-arm64.img"; chmod u+w "$OUT/puredarwin-phone-arm64.img"
cd "$OUT" && sha256sum puredarwin-phone-arm64.img | tee puredarwin-phone-arm64.img.sha256
