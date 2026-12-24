#!/bin/bash
# Baut VibeDesk, prueft es im iPhone-Simulator mit und ohne Monitor und verpackt danach die IPA.
# Aufruf: desk/test.sh <ausgabeordner>
set -uo pipefail
mkdir -p "$1"; OUT=$(cd "$1" && pwd); cd "$(dirname "$0")"; DD="$OUT/../dd"; RC=0
command -v xcodegen >/dev/null || brew install -q xcodegen
xcodegen -q || exit 1
SDK=$(xcrun --sdk iphoneos --show-sdk-version); FLAGS=; [ "${SDK%%.*}" -ge 27 ] && FLAGS=SDK27
echo "SDK $SDK $FLAGS"
errors() { grep -E 'error:|FAILED' "$1" | sort -u | head -60; }
xcodebuild -project VibeDesk.xcodeproj -scheme VibeDesk -configuration Release -destination generic/platform=iOS -derivedDataPath "$DD" SWIFT_ACTIVE_COMPILATION_CONDITIONS="$FLAGS" ARCHS=arm64 build > "$OUT/ipa-build.log" 2>&1 \
  || { errors "$OUT/ipa-build.log"; exit 1; }
grep -hE 'warning:.*(nearly matches|deprecated)' "$OUT/ipa-build.log" | sort -u | head -20
rm -rf "$OUT/Payload"; mkdir "$OUT/Payload"; cp -R "$DD/Build/Products/Release-iphoneos/VibeDesk.app" "$OUT/Payload/"
codesign --force --sign - --timestamp=none "$OUT/Payload/VibeDesk.app" || exit 1 # ohne Zertifikat, SideStore unterschreibt neu
(cd "$OUT" && zip -qry VibeDesk.ipa Payload && rm -rf Payload)
python3 check_ipa.py "$OUT/VibeDesk.ipa" --out "$OUT/build.json" || exit 1
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
c = [(x["name"] == "iPhone 18 Pro", "Pro" in x["name"], [int(n) for n in re.findall(r"\d+", r.split("iOS-")[1])[:2]], x["name"], x["udid"], r) for r in d if re.search(r"\.iOS-\d", r) for x in d[r] if x["name"].startswith("iPhone")]
print("Simulatoren:", sorted({(x[5].split(".")[-1], x[3]) for x in c}), file=sys.stderr)
p = max(c)
print(p[4]); print(p[5], p[3], file=sys.stderr)')
xcodebuild -project VibeDesk.xcodeproj -scheme VibeDesk -configuration Debug -destination "id=$UDID" -derivedDataPath "$DD" SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG $FLAGS" ARCHS=arm64 build-for-testing > "$OUT/sim-build.log" 2>&1 \
  || { errors "$OUT/sim-build.log"; exit 1; }
APP="$DD/Build/Products/Debug-iphonesimulator/VibeDesk.app"; ID=io.github.vibeiosx.desk
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" >/dev/null
xcrun simctl install "$UDID" "$APP"
python3 WebTests/server.py & SERVER=$!; trap 'kill $SERVER' EXIT
screen() { xcrun simctl io "$UDID" screenConfig --display=external "$@"; }
shot() { xcrun simctl io "$UDID" screenshot --display="$2" "$OUT/$1.png" >/dev/null 2>&1; }
selftest() { # name
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" $ID -selftest http://localhost:8791/ > "$OUT/selbsttest-$1.log" 2>&1 &
  ( for _ in $(seq 600); do # steht die Oberflaeche, einmal festhalten, woran
      grep -qa "DESKTEST STEHT" "$OUT/selbsttest-$1.log" && { sample "$(pgrep -f 'VibeDesk.app/VibeDesk' | head -1)" 2 -file "$OUT/steht-$1.txt" >/dev/null 2>&1; break; }
      grep -qa "DESKTEST FERTIG" "$OUT/selbsttest-$1.log" && break; sleep 0.5
    done ) &
  for _ in $(seq 150); do grep -q "DESKTEST FERTIG" "$OUT/selbsttest-$1.log" && break; sleep 2; done
  grep -aE "DESKTEST (PASS|FAIL|INFO|MESSUNG|FERTIG|STAND)" "$OUT/selbsttest-$1.log" | sed "s/^/[$1] /"
  [ -f "$OUT/steht-$1.txt" ] && { echo "[$1] DESKTEST INFO Oberflaeche stand hier:"; sed -n '/Call graph/,/^$/p' "$OUT/steht-$1.txt" | head -45 | cut -c1-200 | sed 's/^/DESKTEST | /'; }
  grep -q "DESKTEST FERTIG" "$OUT/selbsttest-$1.log" || { echo "[$1] FAIL Selbsttest nicht fertig geworden"; RC=1; }
  grep -qa "DESKTEST FAIL" "$OUT/selbsttest-$1.log" && RC=1
}
stand() { grep -a "DESKTEST LAGE" "$OUT/selbsttest-monitor.log" | tail -1 | tr -d '\r'; }
selftest iphone; shot iphone internal
xcrun simctl terminate "$UDID" $ID; sleep 2
[ -n "$FLAGS" ] || { echo "SKIPPED Monitor und Beruehrung: nur mit Xcode 27"; exit $RC; } # aeltere Simulatoren schalten keinen Monitor
screen power on; screen geometry 1920x1080; sleep 20 # der erste Monitor braucht im Simulator am laengsten
selftest monitor; shot monitor external; shot monitor-iphone internal
[[ "$(stand)" == *Monitor* ]] && echo "PASS Monitor zeigt den Desktop" || { [[ "$(stand)" == *"Bildschirme 1 "* ]] && echo "BLOCKED Start mit Monitor: Der Simulator meldet der App keinen" || echo "FAIL Monitor: $(stand)"; RC=1; }
WINDOWS=$(stand | sed 's/.*Fenster \([0-9]*\).*/\1/')
# Wartet bis zu 30 s, dass die App den gewuenschten Bildschirm und alle Fenster meldet
warte() { for _ in $(seq 15); do sleep 2; [[ "$(stand)" == *$1*"Fenster $WINDOWS "* ]] && return 0; done; return 1; }
for i in 1 2 3 4 5; do
  screen power off; warte iPhone; A=$(stand); shot "ab-$i" internal
  screen power on; screen geometry 1920x1080; T=$SECONDS; warte Monitor; B=$(stand); shot "an-$i" external
  if [[ "$A" == *iPhone*"Fenster $WINDOWS "* && "$B" == *Monitor*"Fenster $WINDOWS "* ]]; then echo "PASS Wechsel $i nach $((SECONDS - T)) s"
  elif [[ "$B" == *"Bildschirme 1 "* ]]; then echo "BLOCKED Wechsel $i: Der Simulator meldet der App keinen Monitor"; RC=1 # liegt nicht an der App, ist aber kein Nachweis
  else echo "FAIL Wechsel $i: $A / $B"; RC=1; fi
done
# Was zeigt der Monitor, wenn auf dem iPhone eine andere App vorn ist? Nur festhalten, nicht bewerten
xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null; sleep 5; shot wechsel-monitor external; shot wechsel-iphone internal
xcrun simctl launch "$UDID" $ID >/dev/null; sleep 5; shot zurueck-monitor external
[[ "$(stand)" == *Monitor*"Fenster $WINDOWS "* ]] && echo "PASS Zurueck in der App: $(stand)" || { echo "FAIL Zurueck in der App: $(stand)"; RC=1; }
# Echte Seiten auf dem Monitor, nur zum Ansehen
xcrun simctl terminate "$UDID" $ID; LOG="$OUT/besuch.log"; : > "$LOG"
xcrun simctl launch --console-pty "$UDID" $ID -besuch "https://de.wikipedia.org/wiki/Desktop https://www.youtube.com https://docs.google.com/spreadsheets https://www.office.com https://github.com/utmapp/UTM https://www.openstreetmap.org https://excalidraw.com https://www.tagesschau.de" > "$LOG" 2>&1 &
N=1; for _ in $(seq 360); do
  grep -qa "DESKTEST SEITE $N " "$LOG" && { shot "seite-$N" external; N=$((N + 1)); }
  grep -qa "DESKTEST FERTIG" "$LOG" && break; sleep 1
done
grep -a "DESKTEST SEITE" "$LOG"
screen power off; xcrun simctl uninstall "$UDID" $ID # frischer Zustand fuer den Beruehrungstest
xcodebuild -project VibeDesk.xcodeproj -scheme VibeDesk -configuration Debug -destination "id=$UDID" -derivedDataPath "$DD" SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG $FLAGS" ARCHS=arm64 test-without-building -resultBundlePath "$OUT/ui.xcresult" > "$OUT/ui.log" 2>&1 \
  && echo "PASS Beruehrung und Bildschirmtastatur" || { echo "FAIL Beruehrung und Bildschirmtastatur"; grep -E "error:" "$OUT/ui.log" | head; RC=1; }
xcrun xcresulttool export attachments --path "$OUT/ui.xcresult" --output-path "$OUT/ui-bilder" >/dev/null 2>&1; rm -rf "$OUT/ui.xcresult"
exit $RC
