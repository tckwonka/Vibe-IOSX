#!/bin/bash
# Fehlersuche: startet die gebaute Test-App mehrfach ohne XCTest und haelt Bild und Ausgabe jedes Starts fest.
# Aufruf: diag-sim.sh <app> <ausgabeordner> <udid1> <udid2>   (zwei Simulatoren mit verschiedener Startreihenfolge)
APP=$1; OUT=$2
ID=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
start() { # udid name argumente...
  local U=$1 N=$2; shift 2
  xcrun simctl terminate "$U" "$ID" >/dev/null 2>&1; sleep 1
  xcrun simctl launch --console-pty "$U" "$ID" "$@" > "$OUT/diag-$N.txt" 2>&1 & local C=$!
  sleep 10; xcrun simctl io "$U" screenshot --type=jpeg "$OUT/diag-$N.jpg" >/dev/null 2>&1
  kill $C 2>/dev/null; echo "$N $(stat -f %z "$OUT/diag-$N.jpg")"
}
run() { U=$1; xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" >/dev/null; xcrun simctl install "$U" "$APP"; }
run "$3"
start "$3" a1-normal; start "$3" a2-normal; start "$3" a3-test -UTMTestMode YES; start "$3" a4-normal
start "$3" a5-reset -UTMTestMode YES -UTMTestReset YES; start "$3" a6-original -PDOriginal YES
if [ -n "${4:-}" ]; then
  run "$4"; start "$4" b1-test -UTMTestMode YES -UTMTestReset YES; start "$4" b2-normal; start "$4" b3-test -UTMTestMode YES
fi
