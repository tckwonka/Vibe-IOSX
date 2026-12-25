# Vibe-IOSX: PureDarwin auf dem iPhone

Eine iPhone-App, die PureDarwin (ARM64) lokal in einer virtuellen Maschine startet. Grundlage ist UTM mit eigener deutscher Startansicht, geprüftem Image-Import, deutscher Bildschirmtastatur und Aufteilung auf einen USB-C-Monitor.

**Stand:** In Entwicklung, auf einem echten iPhone noch nicht getestet. Was bestanden ist und was nicht, steht in [RESEARCH.md](RESEARCH.md).

## Was du brauchst

- iPhone mit iOS 15 oder neuer laut Paket (Ziel ist das iPhone 18 Pro), rund 5 GB frei (Image, Sitzung und bis zu 2 GB für den gespeicherten Zustand)
- Windows-PC mit iTunes, USB-Kabel, Apple-ID
- `PureDarwinPhone.ipa` und `puredarwin-desktop-2026.12.1-4.qcow2` (612 MB, enthält PureDarwin schon hochgefahren)

## App installieren

1. [iloader](https://github.com/nab138/iloader/releases/latest) ab Version 2.4.5 auf dem PC installieren (`iloader-windows-x64.msi`). Ältere Versionen scheitern an UTM-Apps. iPhone per Kabel anschließen, entsperren und dem Computer vertrauen.
2. In iloader mit der Apple-ID anmelden. Das machst du selbst, das Programm stammt nicht von Apple. Wer das trennen will, nimmt eine zweite kostenlose Apple-ID. Bei „Auth error -29004“ in den Einstellungen einen anderen Anisette-Server wählen, den Anisette-Zustand zurücksetzen und noch einmal anmelden.
3. „IPA importieren“ wählen und die App-Datei ohne JIT nehmen.
4. Auf dem iPhone unter „VPN und Geräteverwaltung“ dem Profil vertrauen und unter „Datenschutz und Sicherheit“ den Entwicklermodus einschalten. Auf dem Home-Bildschirm heißt die App „UTM SE“, die Startansicht darin zeigt „PureDarwin“.

**Alle 7 Tage erneuern:** Mit kostenloser Apple-ID läuft die App nach 7 Tagen ab, mit bezahltem Entwicklerkonto nach 365 Tagen. Dann iPhone anschließen und Schritt 3 mit derselben Apple-ID wiederholen. Die App vorher **nicht löschen**, sonst sind Image und Sitzung weg. Mit kostenloser Apple-ID gehen höchstens drei solche Apps gleichzeitig.

SideStore könnte das Erneuern ohne PC übernehmen, braucht dafür aber eine VPN-App auf dem iPhone. Die übliche, LocalDevVPN, hat Apple im Dezember 2026 aus dem App Store entfernt. Der Ersatzweg über WireGuard klappt nach fremden Berichten nicht bei allen und ist hier nicht getestet. Die Variante mit JIT braucht StikDebug und damit ebenfalls so eine VPN-App, deshalb zuerst ohne JIT.

## Erste Sitzung

1. Die `.qcow2`-Datei in „Dateien“ in den Ordner der App kopieren. Die App findet sie beim Öffnen: „Gefundenes Image einrichten“. Oder „Image auswählen“.
2. „Tastatur im Gast“ auf Deutsch lassen, „Starten“ tippen. Beim ersten Mal setzt die App den mitgelieferten, schon hochgefahrenen Zustand fort: am PC steht der Schreibtisch mit Terminal nach rund 10 Sekunden. Klappt das nicht, sagt die App es, und der nächste Start läuft normal. Nach dem Ausschalten im Gast startet PureDarwin immer normal, am PC zwei bis drei Minuten in der QEMU-Version der App. Auf dem iPhone ist beides noch nicht gemessen.
3. PureDarwin meldet das Konto „user“ ohne Passwort an. Geschützt ist die Sitzung nur durch die Sperre des iPhones.
4. **Pause machen:** einfach zum Home-Bildschirm wechseln oder auf Pause tippen. Die App speichert die Sitzung, danach steht auf der Startansicht „Fortsetzen“. Die App erst nach etwa 30 Sekunden ganz schließen, vorher ist das Speichern vielleicht nicht fertig.
5. **Ganz beenden:** im Gast über das Menü ausschalten. Den Ausschaltknopf der App nur im Notfall nehmen, er zieht den Stecker, und dabei können Dateien verloren gehen.

@ liegt auf der rechten Wahltaste + L, wie am Mac. Mit einem Monitor an USB-C zeigt der Monitor den Gast und das iPhone wird Trackpad und Tastatur.

**Dateien und Text austauschen** (am PC mit dem Desktop geprüft, in der App bisher nur das Einfügen des Befehls): In der Startansicht „Kopplungsbefehl kopieren“, in PureDarwin ein Terminal öffnen, über der Bildschirmtastatur auf Einfügen tippen, rund zehn Sekunden warten, bis der Befehl ganz dasteht, und bestätigen. Der Befehl steht auch in der Startansicht und lässt sich abtippen, er gilt eine Stunde. In einem neuen Terminal zeigt `iphone` die Befehle: `iphone senden`, `iphone holen`, `iphone text`. Die Dateien liegen in „Dateien“ im Ordner „Austausch“ der App. Die App muss dafür offen sein.

Die Prüfliste für das echte iPhone steht in [GERAETETEST.md](GERAETETEST.md).

## Zurück zum Anfang

„Auf Auslieferungszustand zurücksetzen“ löscht die Sitzung im Gast, das geprüfte Image bleibt. Danach geht der erste Start wieder schnell. Die App zu löschen entfernt alles.

## Entwicklung

| Zweck | Befehl |
|---|---|
| Umgebung prüfen | `scripts/doctor.ps1` (vorher `config.example.json` nach `config.local.json` kopieren) |
| IPA bauen und auf vphone testen | `scripts/run.ps1 -Ref main`, mit Desktop zusätzlich `-Guest` |
| IPA nur bauen | GitHub Actions „IPA bauen“, Variante `se` (ohne JIT) oder `jit` |
| App im iPhone-Simulator testen | GitHub Actions „App im Simulator testen“ |
| Desktop auf dem PC abnehmen | `py scripts/desktop_test.py --help` |
| Shell auf dem PC abnehmen | `py scripts/guest_test.py --help` |
| Desktop-Image bauen | WSL2 mit Nix: `scripts/wsl-setup.sh`, `scripts/wsl-build-phone.sh`, dann `scripts/make_guest.py` |
| Schnellstart in das Image packen | `scripts/make_state.py` mit QEMU 10.0.12-utm, dann `scripts/pack_state.py`. Nötig nach jeder Änderung an QEMU oder an den Geräten der App |

Platz auf dem PC: rund 50 GB für den Image-Bau, 150 GB für das vphone-Telefon. Versionen und Prüfsummen stehen in `ios/upstream.json`. Lizenzen: [NOTICE](NOTICE).
