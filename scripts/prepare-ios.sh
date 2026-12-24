#!/bin/bash
# Holt UTM am festgelegten Commit, die vorgebauten Abhaengigkeiten und wendet unsere Patches an.
# Aufruf: prepare-ios.sh <ios-tci|ios|ios_simulator> <arbeitsordner>   (GH_TOKEN fuer den Artefakt-Download)
set -euo pipefail
PLATFORM=$1; WORK=$2; ROOT=$(cd "$(dirname "$0")/.." && pwd)
val() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))
for k in sys.argv[2:]: d=d[k]
print(d)' "$ROOT/ios/upstream.json" "$@"; }
if [ ! -d "$WORK/.git" ]; then
  git init -q "$WORK"
  git -C "$WORK" fetch -q --depth 1 "$(val repository)" "$(val commit)"
  git -C "$WORK" checkout -q --detach FETCH_HEAD
  git -C "$WORK" submodule update -q --init --recursive --depth 1
fi
[ "$(git -C "$WORK" rev-parse HEAD)" = "$(val commit)" ]
if ! ls -d "$WORK/sysroot-$PLATFORM-arm64" >/dev/null 2>&1; then
  ZIP=$(mktemp -d)/sysroot.zip
  gh api "repos/utmapp/UTM/actions/artifacts/$(val sysroots "$PLATFORM" artifact)/zip" > "$ZIP"
  echo "$(val sysroots "$PLATFORM" sha256)  $ZIP" | shasum -a 256 -c -
  unzip -p "$ZIP" sysroot.tgz | tar -xzf - -C "$WORK"; rm "$ZIP"
fi
# QEMU_FROM=<plattform> tauscht nur die QEMU-Bibliotheken aus, z. B. die ohne JIT fuer den Simulatortest
if [ -n "${QEMU_FROM:-}" ]; then
  TMP=$(mktemp -d)
  gh api "repos/utmapp/UTM/actions/artifacts/$(val sysroots "$QEMU_FROM" artifact)/zip" > "$TMP/s.zip"
  echo "$(val sysroots "$QEMU_FROM" sha256)  $TMP/s.zip" | shasum -a 256 -c -
  unzip -p "$TMP/s.zip" sysroot.tgz | tar -xzf - -C "$TMP"; rm "$TMP/s.zip"
  for f in "$TMP"/sysroot-*/Frameworks/qemu-aarch64-softmmu.framework; do
    T="$WORK/sysroot-$PLATFORM-arm64/Frameworks/$(basename "$f")"
    ! cmp -s "$f/$(basename "$f" .framework)" "$T/$(basename "$f" .framework)"  # muss eine andere Engine sein
    rm -rf "$T"; cp -R "$f" "$T"; echo "Engine aus $QEMU_FROM: $(basename "$f")"
  done
  rm -rf "$TMP"
  # Diese Engine kennt weder split-wx noch usb-redir, also dieselben Schalter wie in UTMs SE-Variante
  case $QEMU_FROM in *-tci) sed -i '' -e 's/"WITH_JIT=1"/"WITH_QEMU_TCI=1"/' -e '/"WITH_USB=1",/d' \
    -e '/SWIFT_ACTIVE/{s/WITH_JIT/WITH_QEMU_TCI/;s/WITH_USB //;}' "$WORK/UTM.xcodeproj/project.pbxproj" ;; esac
fi
# UTMs UEFI-Firmware zeigt mit ramfb kein Bild (kein GOP), die aus QEMU 11.2 schon. Siehe RESEARCH.md.
FW=$(find "$WORK/sysroot-$PLATFORM-arm64" -name "$(val firmware name)" | head -1); [ -n "$FW" ]
curl -sSfL -o "$FW.bz2" "$(val firmware url)"
echo "$(val firmware sha256_bz2)  $FW.bz2" | shasum -a 256 -c -
bunzip2 -f "$FW.bz2"
echo "$(val firmware sha256)  $FW" | shasum -a 256 -c -
for p in "$ROOT"/ios/patches/*.patch; do [ -e "$p" ] || continue; echo "Patch $(basename "$p")"; git -C "$WORK" apply --whitespace=nowarn "$p"; done
[ -d "$ROOT/ios/overlay" ] && cp -R "$ROOT/ios/overlay/." "$WORK/"
python3 "$ROOT/ios/register_files.py" "$WORK"
echo "PRODUCT_BUNDLE_PREFIX = $(val bundle_prefix)" > "$WORK/CodeSigning.xcconfig"
ls -d "$WORK"/sysroot-*
