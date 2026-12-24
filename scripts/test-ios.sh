#!/bin/bash
# Baut die App fuer den Simulator, laeuft die Tests und startet auf Wunsch einen echten Gast darin.
# Aufruf: test-ios.sh <arbeitsordner> <ausgabeordner> [gast.qcow2]
set -uo pipefail
WORK=$1; mkdir -p "$2"; OUT=$(cd "$2" && pwd); GUEST=${3:-}; ROOT=$(cd "$(dirname "$0")/.." && pwd)
# ENGINE=tcti nimmt die Engine ohne JIT, die auch in der IPA "se" steckt
[ "${ENGINE:-jit}" = tcti ] && export QEMU_FROM=ios_simulator-tci
"$ROOT/scripts/prepare-ios.sh" ios_simulator "$WORK" || exit 1
cd "$WORK"
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
runtimes = {r: [int(x) for x in m.group(1).split("-")] for r in d if (m := re.search(r"\.iOS-(\d+(?:-\d+)*)$", r))}
for r in sorted(runtimes, key=runtimes.get, reverse=True):
    phones = [x for x in d[r] if x["name"].startswith("iPhone")]
    phones.sort(key=lambda x: "Pro" not in x["name"])
    if phones:
        print(phones[0]["udid"]); print(r, phones[0]["name"], file=sys.stderr); break')
[ -n "$UDID" ] || { echo "kein iPhone-Simulator"; exit 1; }
DD="$WORK/dd"
xc() { xcodebuild "$1" -project UTM.xcodeproj -scheme iOS -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DD" \
  -skipPackagePluginValidation -collect-test-diagnostics never PRODUCT_BUNDLE_PREFIX=com.utmapp.test ARCHS=arm64 CODE_SIGNING_ALLOWED=NO "${@:2}"; }
xc build-for-testing > "$OUT/sim-build.log" 2>&1 || { grep -E 'error:|FAILED' "$OUT/sim-build.log" | sort -u | head -40; exit 1; }
APP=$(find "$DD/Build/Products" -maxdepth 2 -name 'UTM.app' | head -1)
if [ "${DIAG:-}" = true ]; then
  xcrun simctl list devices available > "$OUT/simulatoren.txt"
  OLD=$(python3 - "$OUT/simulatoren.txt" <<'PY'
import re, sys
runtime = ""
for line in open(sys.argv[1]):
    if line.startswith("--"): runtime = line
    m = re.search(r"iPhone.*\(([0-9A-F-]{36})\)", line)
    if m and "iOS 27.2" in runtime: print(m.group(1))
PY
)
  bash "$ROOT/scripts/diag-sim.sh" "$APP" "$OUT" "$UDID" $(echo "$OLD" | grep -v "$UDID" | head -1)
  exit 0
fi
RC=0
ID=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
# Erst die Oberflaeche, dann die Einzeltests: diese starten die App ohne Fenster, und iOS merkt sich diese leere Szene
xc test-without-building -resultBundlePath "$OUT/ui.xcresult" -only-testing:UTMUITests-iOS/PureDarwinUITests/testHomeScreenAndAdvancedSettings \
  > "$OUT/sim-ui.log" 2>&1 || RC=1
xc test-without-building -resultBundlePath "$OUT/unit.xcresult" -only-testing:UTMTests-iOS/PureDarwinTests \
  -only-testing:UTMTests-iOS/QemuArgumentsTests > "$OUT/sim-test.log" 2>&1 || RC=1
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" >/dev/null; xcrun simctl uninstall "$UDID" "$ID"
if [ -n "$GUEST" ]; then
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl spawn "$UDID" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  DOCS="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Documents"; mkdir -p "$DOCS"; cp "$GUEST" "$DOCS/"
  xc test-without-building -resultBundlePath "$OUT/guest.xcresult" -only-testing:UTMUITests-iOS/PureDarwinUITests/testGuestBoots \
    > "$OUT/sim-guest.log" 2>&1 || RC=1
  DOCS="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Documents"
  cp "$DOCS"/PureDarwin.utm/Data/debug.log "$OUT/guest-qemu.log" 2>/dev/null; ls -la "$DOCS" "$DOCS/PureDarwin.utm/Data" > "$OUT/guest-files.txt" 2>&1
fi
for r in ui unit guest; do
  [ -d "$OUT/$r.xcresult" ] || continue
  xcrun xcresulttool export attachments --path "$OUT/$r.xcresult" --output-path "$OUT/$r-bilder" >/dev/null 2>&1
  xcrun xcresulttool get test-results summary --path "$OUT/$r.xcresult" > "$OUT/$r-summary.json" 2>/dev/null
  tar -czf "$OUT/$r.xcresult.tgz" -C "$OUT" "$r.xcresult"; rm -rf "$OUT/$r.xcresult"
done
if [ -n "$GUEST" ]; then
  # Text im letzten Bild vor und nach dem Tippen: Eingabezeile da, Befehl und Antwort erst danach, kein Neustart
  python3 - "$OUT/guest-bilder" > "$OUT/bilder.txt" <<'PY'
import json, os, sys
d = sys.argv[1]
shots = {a["suggestedHumanReadableName"].split("_")[0]: a["exportedFileName"] for t in json.load(open(d + "/manifest.json")) for a in t["attachments"]}
print(os.path.join(d, max((n, f) for n, f in shots.items() if n.startswith("boot-"))[1]))
print(os.path.join(d, shots["getippt"]))
print(os.path.join(d, shots.get("fortgesetzt", "fehlt")))
PY
  { read -r BEFORE; read -r AFTER; read -r RESUMED; } < "$OUT/bilder.txt"
  tesseract "$BEFORE" "$OUT/text-vorher" --psm 6 2>/dev/null && tesseract "$AFTER" "$OUT/text-nachher" --psm 6 2>/dev/null || RC=1
  if grep -q "Darwin/arm64" "$OUT/text-vorher.txt" && ! grep -q "uid=" "$OUT/text-vorher.txt" && grep -qE "uid=.?[0O].*wheel" "$OUT/text-nachher.txt"; then
    echo "PASS Bildschirmtastatur: der Gast beantwortet den getippten Befehl id"
  else
    echo "FAIL Bildschirmtastatur: keine Antwort auf id im Bild"; tail -5 "$OUT/text-nachher.txt"; RC=1
  fi
  # Nach dem Fortsetzen steht die alte Ausgabe noch da; ein Neustart haette sie geloescht
  tesseract "$RESUMED" "$OUT/text-fortgesetzt" --psm 6 2>/dev/null
  if grep -qE "uid=.?[0O].*wheel" "$OUT/text-fortgesetzt.txt" 2>/dev/null; then
    echo "PASS Fortsetzen: die Ausgabe von vorher steht nach dem Beenden der App noch da"
  else
    echo "FAIL Fortsetzen: alte Ausgabe fehlt im Bild"; RC=1
  fi
fi
grep -hE "Test Case .*(passed|failed|skipped)|error:" "$OUT"/sim-*.log | sort -u | tail -80
exit $RC
