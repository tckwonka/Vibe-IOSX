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
for p in "$ROOT"/ios/patches/*.patch; do [ -e "$p" ] || continue; echo "Patch $(basename "$p")"; git -C "$WORK" apply --whitespace=nowarn "$p"; done
[ -d "$ROOT/ios/overlay" ] && cp -R "$ROOT/ios/overlay/." "$WORK/"
python3 "$ROOT/ios/register_files.py" "$WORK"
echo "PRODUCT_BUNDLE_PREFIX = $(val bundle_prefix)" > "$WORK/CodeSigning.xcconfig"
ls -d "$WORK"/sysroot-*
