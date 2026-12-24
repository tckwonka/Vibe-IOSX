#!/bin/bash
# Fehlersuche: startet die gebaute Test-App ohne XCTest und haelt Bild, Ausgabe und Threads fest.
# Aufruf: diag-sim.sh <app> <ausgabeordner> <udid>...
APP=$1; OUT=$2; shift 2
ID=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
for U in "$@"; do
  xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" >/dev/null; xcrun simctl install "$U" "$APP"
  for M in "normal|" "test|-UTMTestMode YES -UTMTestReset YES" "original|-UTMTestMode YES -PDOriginal YES"; do
    N=${M%%|*}; A=${M#*|}
    xcrun simctl launch --terminate-running-process --stdout="/tmp/$N.out" --stderr="/tmp/$N.err" "$U" "$ID" $A | tee /tmp/pid
    sleep 12; P=$(awk '{print $2}' /tmp/pid)
    xcrun simctl io "$U" screenshot "$OUT/diag-$U-$N.png" >/dev/null 2>&1
    ps -p "$P" >/dev/null && sample "$P" 2 -file "$OUT/diag-$U-$N.sample.txt" >/dev/null 2>&1 || echo "$N: Prozess $P beendet"
    cp "/tmp/$N.out" "$OUT/diag-$U-$N.out"; cp "/tmp/$N.err" "$OUT/diag-$U-$N.err"
  done
  xcrun simctl spawn "$U" log show --last 2m --style compact --predicate 'process == "UTM"' > "$OUT/diag-$U.log" 2>/dev/null
done
