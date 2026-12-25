#!/bin/bash
# Baut eine unsignierte IPA fuer echte ARM64-iPhones und prueft das Ergebnis.
# Aufruf: build-ios.sh <se|jit> <arbeitsordner> <ausgabeordner>
set -euo pipefail
VARIANT=$1; WORK=$2; mkdir -p "$3"; OUT=$(cd "$3" && pwd); ROOT=$(cd "$(dirname "$0")/.." && pwd)
case $VARIANT in
  se)  PLATFORM=ios-tci; SCHEME=iOS-SE; MODE=ipa-se; APP="UTM SE"; SUFFIX=UTM-SE ;;
  jit) PLATFORM=ios;     SCHEME=iOS;    MODE=ipa;    APP="UTM";    SUFFIX=UTM ;;
  *) echo "unbekannte Variante"; exit 2 ;;
esac
PREFIX=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["bundle_prefix"])' "$ROOT/ios/upstream.json")
"$ROOT/scripts/prepare-ios.sh" "$PLATFORM" "$WORK"
cd "$WORK"
command -v ldid >/dev/null || brew install -q ldid
sed -i '' "s/com\.utmapp\.UTM/$PREFIX.UTM/g" scripts/package.sh
# UTM gibt der JIT-App interne Apple-Rechte fuer Jailbreaks mit. iOS verweigert damit den Start (Fehler 85), und eine Apple-ID kann
# sie ohnehin nicht vergeben. JIT kommt bei uns vom Debugger, dafuer genuegt get-task-allow.
python3 - scripts/package.sh <<'PY'
import re, sys
s = open(sys.argv[1]).read()
s, n = re.subn(r"\t<key>dynamic-codesigning</key>\n.*?<key>com\.apple\.private\.memorystatus</key>\n\t<true/>\n", "", s, flags=re.S)
assert n == 2, n
open(sys.argv[1], "w").write(s)
PY
./scripts/build_utm.sh -k iphoneos -s "$SCHEME" -a arm64 -o "$PWD/build-$VARIANT" > "$OUT/xcodebuild.log" 2>&1 || { grep -E 'error:|FAILED' "$OUT/xcodebuild.log" | sort -u | head -40; exit 1; }
rm -rf pkg; mkdir pkg
./scripts/package.sh "$MODE" "$PWD/build-$VARIANT.xcarchive" "$PWD/pkg" > "$OUT/package.log" 2>&1 || { tail -30 "$OUT/package.log"; exit 1; }
mv "pkg/$APP.ipa" "$OUT/PureDarwinPhone.ipa"
python3 "$ROOT/scripts/check_ipa.py" "$OUT/PureDarwinPhone.ipa" --bundle-id "$PREFIX.$SUFFIX" --variant "$VARIANT" --out "$OUT/build.json"
