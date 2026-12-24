#!/bin/bash
# Baut das Desktop-Image fuer das iPhone. Aufruf: wsl-build-phone.sh <zielordner>
set -euo pipefail
OUT=$1; HERE=$(cd "$(dirname "$0")" && pwd); cd /root/PureDarwin
for p in "$HERE"/guest-patches/*.patch; do
  git apply --reverse --check "$p" 2>/dev/null || { echo "Patch $(basename "$p")"; git apply "$p"; }
done
echo "import $HERE/phone-image.nix { flake = \"git+file:///root/PureDarwin?submodules=1\"; }" > /tmp/phone.nix
nix build --impure -f /tmp/phone.nix -o /root/result-phone --max-jobs 6 --cores 4
IMG=$(find -L /root/result-phone -name '*.img' | head -1); mkdir -p "$OUT"
cp --sparse=always "$IMG" "$OUT/puredarwin-phone-arm64.img"; chmod u+w "$OUT/puredarwin-phone-arm64.img"
# Hash der Quelle; die Kopie wird unter Windows dagegen geprueft (sha256sum ueber /mnt scheitert bei grossen Dateien)
SUM=$(sha256sum "$IMG" | cut -d' ' -f1); echo "$SUM *puredarwin-phone-arm64.img" | tee "$OUT/puredarwin-phone-arm64.img.sha256"
