#!/bin/bash
# Baut die App fuer den Simulator, laeuft die Tests und startet auf Wunsch einen echten Gast darin.
# Aufruf: test-ios.sh <arbeitsordner> <ausgabeordner> [gast.qcow2]
set -uo pipefail
WORK=$1; mkdir -p "$2"; OUT=$(cd "$2" && pwd); GUEST=${3:-}; ROOT=$(cd "$(dirname "$0")/.." && pwd)
# ENGINE=tcti nimmt die Engine ohne JIT, die auch in der IPA "se" steckt
SKIP=
[ "${ENGINE:-jit}" = tcti ] && export QEMU_FROM=ios_simulator-tci && SKIP=-skip-testing:UTMTests-iOS/QemuArgumentsTests/testSplitWxFollowsJitEntitlement  # split-wx kennt sie nicht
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
# App einmal vorab starten: der erste Start auf einem frischen Simulator dauert auf dem Runner laenger, als XCTest wartet
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" >/dev/null; xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" "$ID" >/dev/null 2>&1; sleep 60; xcrun simctl terminate "$UDID" "$ID" 2>/dev/null
# Erst die Oberflaeche, dann die Einzeltests: diese starten die App ohne Fenster, und iOS merkt sich diese leere Szene
# Der Simulator bleibt manchmal schon beim Start der App haengen (Laeufe 51715968745 und 51732194447: eine Stunde ohne Zeile).
# Dann nach der Frist abbrechen, Auslastung und Aufrufstapel der App sichern und genau einmal wiederholen.
# Ein fehlgeschlagener Test wird nicht wiederholt.
run() { # run <name> <minuten> <protokoll> <weitere Angaben fuer xcodebuild>
  local name=$1 min=$2 log=$3 n P W R; shift 3
  for n in 1 2; do
    rm -rf "$OUT/$name.xcresult"; rm -f "$OUT/haengt"
    xc test-without-building -resultBundlePath "$OUT/$name.xcresult" "$@" > "$OUT/$log" 2>&1 & P=$!
    ( for _ in $(seq $((min * 6))); do sleep 10; kill -0 $P 2>/dev/null || exit; done; touch "$OUT/haengt"
      { uptime; ps -Ao pcpu,etime,comm -r | head -15; sample "$(pgrep -nx UTM)" 5; } > "$OUT/haengt-$name-$n.txt" 2>&1
      pkill -9 -f "$name.xcresult" ) & W=$!
    wait $P; R=$?; wait $W
    [ -f "$OUT/haengt" ] || { [ $R = 0 ] || RC=1; return; }
    rm -f "$OUT/haengt"; cp "$OUT/$log" "$OUT/haengt-$name-$n.log"; echo "Simulator haengt bei $name, Anlauf $n nach $min Minuten abgebrochen"
    xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" >/dev/null
  done
  echo "BLOCKED $name: Simulator haengt zweimal"; exit 1
}
run ui 12 sim-ui.log -only-testing:UTMUITests-iOS/PureDarwinUITests/testHomeScreenAndAdvancedSettings
run unit 12 sim-test.log -only-testing:UTMTests-iOS/PureDarwinTests -only-testing:UTMTests-iOS/QemuArgumentsTests $SKIP
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" >/dev/null; xcrun simctl uninstall "$UDID" "$ID"
if [ -n "$GUEST" ]; then
  # Konsole des Gasts mitschreiben: startet er von selbst neu, steht der Grund darin
  T="$(find "$APP" -name "config-$(basename "$GUEST" .qcow2).plist")"; rm -f /tmp/pd-konsole.log
  /usr/libexec/PlistBuddy -c "Add :QEMU:AdditionalArguments:0 string -serial" -c "Add :QEMU:AdditionalArguments:1 string file:/tmp/pd-konsole.log" "$T" || exit 1
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl spawn "$UDID" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  DOCS="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Documents"; mkdir -p "$DOCS"; cp "$GUEST" "$DOCS/"
  ( # Meldet dem Test, sobald die Eingabezeile im Bild steht. Ein ruhiges Bild allein kann auch eine Pause im Start sein.
    # Texterkennung nur einmal je ruhigem Bild und mit einem Thread: sie bremst sonst den Gast bis zum Neustart.
    B=/tmp/pd-boot; rm -rf $B; mkdir -p $B; LAST=; SEEN=
    for _ in $(seq 150); do
      sleep 10
      xcrun simctl io "$UDID" screenshot $B/bild.png >/dev/null 2>&1; NOW=$(shasum $B/bild.png | cut -c1-40)
      if [ "$NOW" = "$LAST" ] && [ "$NOW" != "$SEEN" ]; then
        SEEN=$NOW; OMP_THREAD_LIMIT=1 nice -n 19 tesseract $B/bild.png $B/text --psm 6 >/dev/null 2>&1
        grep -qE "arm64.*console" $B/text.txt && { touch $B/bereit; break; }
      fi
      LAST=$NOW
    done ) &
  xc test-without-building -resultBundlePath "$OUT/guest.xcresult" -only-testing:UTMUITests-iOS/PureDarwinUITests/testGuestBoots \
    > "$OUT/sim-guest.log" 2>&1 || RC=1
  xcrun simctl terminate "$UDID" "$ID"; sleep 3
  SYNC=/tmp/pd-monitor; rm -rf $SYNC; mkdir -p $SYNC "$OUT/monitor"
  ( # Monitor: der Simulator schaltet einen zweiten Bildschirm ein und aus wie beim An- und Abstecken
    for _ in $(seq 120); do [ -f $SYNC/bereit ] && break; sleep 5; done
    [ -f $SYNC/bereit ] || exit
    screen() { xcrun simctl io "$UDID" screenConfig --display=external "$@"; }
    for i in 1 2 3 4 5; do
      # Bleibt der Monitor ganz schwarz, hat ihn vermutlich der Simulator nicht angeschlossen: neu anstecken, hoechstens zweimal je Wechsel.
      # Jede Wiederholung steht mit Systemprotokoll im Ergebnis. Ein Bild ohne Gast wird nicht wiederholt.
      for n in 1 2 3; do
        screen power on; screen geometry 1920x1080; T0=$(date +%s); R=
        # Wartet hoechstens 45 s auf ein Bild und haelt fest, wie lange es gedauert hat. Schwarz sind keine 40 KB, der Gast ueber 100 KB.
        while :; do
          sleep 3; xcrun simctl io "$UDID" screenshot --display=external "$OUT/monitor/extern-$i.png"; T=$(($(date +%s) - T0))
          [ $(wc -c < "$OUT/monitor/extern-$i.png") -gt 100000 ] && { R=$T; break; }
          [ $T -ge 45 ] && { R=nie; break; }
        done
        echo "$i $R" >> "$OUT/monitor/zeiten.txt"
        [ $R = nie ] && [ $n -lt 3 ] && [ $(wc -c < "$OUT/monitor/extern-$i.png") -lt 40000 ] || break
        echo "$i schwarz, neu angesteckt" >> "$OUT/monitor/zeiten.txt"
        xcrun simctl spawn "$UDID" log show --style compact --last 1m --predicate 'eventMessage CONTAINS[c] "external" OR eventMessage CONTAINS[c] "FBSDisplay"' 2>/dev/null | tail -300 > "$OUT/monitor/system-$i-$n.log"
        screen power off; sleep 6
      done
      xcrun simctl io "$UDID" screenshot --display=internal "$OUT/monitor/iphone-$i.png"
      screen power off; sleep 6
      xcrun simctl io "$UDID" screenshot --display=internal "$OUT/monitor/ohne-$i.png"
    done
    touch $SYNC/fertig ) > "$OUT/monitor.log" 2>&1 &
  xc test-without-building -resultBundlePath "$OUT/resume.xcresult" -only-testing:UTMUITests-iOS/PureDarwinUITests/testGuestResumes \
    > "$OUT/sim-resume.log" 2>&1 || RC=1
  DOCS="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Documents"
  cp "$DOCS"/PureDarwin.utm/Data/debug.log "$OUT/guest-qemu.log" 2>/dev/null; ls -la "$DOCS" "$DOCS/PureDarwin.utm/Data" > "$OUT/guest-files.txt" 2>&1
fi
for r in ui unit guest resume; do
  [ -d "$OUT/$r.xcresult" ] || continue
  xcrun xcresulttool export attachments --path "$OUT/$r.xcresult" --output-path "$OUT/$r-bilder" >/dev/null 2>&1
  xcrun xcresulttool get test-results summary --path "$OUT/$r.xcresult" > "$OUT/$r-summary.json" 2>/dev/null
  rm -rf "$OUT/$r.xcresult"
done
if [ -n "$GUEST" ]; then
  cp /tmp/pd-konsole.log "$OUT/konsole.log" 2>/dev/null
  if [ "$(grep -ac "panic(cpu" "$OUT/konsole.log" 2>/dev/null)" -gt 0 ]; then
    echo "FAIL Stabilitaet: der Kernel des Gasts ist abgestuerzt"; grep -a -A3 "panic(cpu" "$OUT/konsole.log" | cut -c1-400 | head -20; RC=1
  fi
  # Text im letzten Bild vor und nach dem Tippen: Eingabezeile da, Befehl und Antwort erst danach, kein Neustart
  python3 - "$OUT/guest-bilder" "$OUT/resume-bilder" > "$OUT/bilder.txt" <<'PY'
import json, os, sys
shots = {}
for d in filter(os.path.isdir, sys.argv[1:]):
    for t in json.load(open(d + "/manifest.json")):
        for a in t["attachments"]: shots[a["suggestedHumanReadableName"].split("_")[0]] = os.path.join(d, a["exportedFileName"])
print(max(((n, f) for n, f in shots.items() if n.startswith("boot-")), default=("", "fehlt"))[1])
print(shots.get("getippt", "fehlt"))
print(shots.get("fortgesetzt", "fehlt"))
PY
  { read -r BEFORE; read -r AFTER; read -r RESUMED; } < "$OUT/bilder.txt"
  # Antwort von id. Den Anfang der Zeile (uid=0) liest tesseract nicht zuverlaessig.
  ANSWER="gid=.?[0O].?wheel.*groups="
  tesseract "$BEFORE" "$OUT/text-vorher" --psm 6 2>/dev/null && tesseract "$AFTER" "$OUT/text-nachher" --psm 6 2>/dev/null || RC=1
  if grep -q "Darwin/arm64" "$OUT/text-vorher.txt" && ! grep -q "gid=" "$OUT/text-vorher.txt" && grep -qE "$ANSWER" "$OUT/text-nachher.txt"; then
    echo "PASS Bildschirmtastatur: der Gast beantwortet den getippten Befehl id"
  else
    echo "FAIL Bildschirmtastatur: keine Antwort auf id im Bild"; tail -5 "$OUT/text-nachher.txt"; RC=1
  fi
  # Das Konsolen-Image hat weder curl noch Netz: hier zaehlt, dass der Kopplungsbefehl Zeichen fuer Zeichen ankommt
  if tr -d '\n' < "$OUT/text-nachher.txt" | grep -qE "curl -s 10.0.2.2.48620/[0-9O]{6}.sh" && grep -qE "not found.? ?curl" "$OUT/text-nachher.txt"; then
    echo "PASS Einfuegen: der Kopplungsbefehl kommt im Gast an und wird ausgefuehrt"
  else
    echo "FAIL Einfuegen: Kopplungsbefehl fehlt oder ist veraendert"; tail -8 "$OUT/text-nachher.txt"; RC=1
  fi
  # Nach dem Fortsetzen steht die alte Ausgabe noch da; ein Neustart haette sie geloescht
  tesseract "$RESUMED" "$OUT/text-fortgesetzt" --psm 6 2>/dev/null
  if grep -qE "$ANSWER" "$OUT/text-fortgesetzt.txt" 2>/dev/null; then
    echo "PASS Fortsetzen: die Ausgabe von vorher steht nach dem Beenden der App noch da"
  else
    echo "FAIL Fortsetzen: alte Ausgabe fehlt im Bild"; RC=1
  fi
  # Angesteckt: Gast auf dem Monitor, nicht auf dem iPhone. Abgesteckt: dieselbe Sitzung wieder auf dem iPhone
  echo "Sekunden bis zum Bild auf dem Monitor:"; cat "$OUT/monitor/zeiten.txt"
  GOOD=0; reads() { tesseract "$OUT/monitor/$1.png" - --psm 6 2>/dev/null | grep -qE "$ANSWER"; }
  for i in 1 2 3 4 5; do
    E=nein; P=nein; O=nein; reads extern-$i && E=ja; reads iphone-$i && P=ja; reads ohne-$i && O=ja
    echo "Wechsel $i: Gast auf dem Monitor $E, dabei auf dem iPhone $P, nach dem Abstecken auf dem iPhone $O"
    [ $E$P$O = janeinja ] && GOOD=$((GOOD+1))
  done
  if [ $GOOD = 5 ]; then echo "PASS Monitor: fuenf Wechsel ohne Sitzungsverlust"; else echo "FAIL Monitor: $GOOD von 5 Wechseln"; RC=1; fi
fi
grep -hE "Test Case .*(passed|failed|skipped)|error:" "$OUT"/sim-*.log | sort -u | tail -80
exit $RC
