# Vibe-IOSX: PureDarwin auf dem iPhone

Eine iPhone-App, die PureDarwin (ARM64) lokal in einer virtuellen Maschine startet. Grundlage ist UTM mit eigener deutscher Startansicht, geprüftem Image-Import, deutscher Bildschirmtastatur und Aufteilung auf einen USB-C-Monitor.

**Stand:** In Entwicklung, auf einem echten iPhone noch nicht getestet. Was bestanden ist und was nicht, steht in [RESEARCH.md](RESEARCH.md).

## Was du brauchst

- iPhone mit iOS 15 oder neuer laut Paket (Ziel ist das iPhone 18 Pro), rund 3 GB frei
- Windows-PC mit iTunes, USB-Kabel, Apple-ID
- `PureDarwinPhone.ipa` und `puredarwin-desktop-2026.12.1-2.qcow2` (515 MB)

## App installieren

1. [iloader](https://github.com/nab138/iloader) auf dem PC öffnen, iPhone anschließen, SideStore installieren. Mit der Apple-ID meldest du dich dort selbst an.
2. Auf dem iPhone unter „VPN und Geräteverwaltung“ dem Profil vertrauen und unter „Datenschutz und Sicherheit“ den Entwicklermodus einschalten.
3. LocalDevVPN einschalten, in SideStore die IPA öffnen und installieren.

Mit kostenloser Apple-ID muss die App alle 7 Tage in SideStore erneuert werden, mit bezahltem Entwicklerkonto alle 365 Tage. Nur zum Erneuern braucht es Netz und LocalDevVPN.

## Erste Sitzung

1. Die `.qcow2`-Datei in „Dateien“ in den Ordner der App kopieren. Die App findet sie beim Öffnen: „Gefundenes Image einrichten“. Oder „Image auswählen“.
2. „Tastatur im Gast“ auf Deutsch lassen, „Starten“ tippen. Am PC dauert der Start gut eine Minute, auf dem iPhone ist er noch nicht gemessen und wird deutlich länger dauern.
3. Im Gast ein Passwort für den Benutzer festlegen. Danach erscheint der Desktop.
4. **Zum Beenden immer im Gast über das Menü ausschalten**, sonst können Dateien verloren gehen.

@ liegt auf der rechten Wahltaste + L, wie am Mac. Mit einem Monitor an USB-C zeigt der Monitor den Gast und das iPhone wird Trackpad und Tastatur.

## Zurück zum Anfang

„Auf Auslieferungszustand zurücksetzen“ löscht die Sitzung im Gast, das geprüfte Image bleibt. Die App zu löschen entfernt alles.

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

Platz auf dem PC: rund 50 GB für den Image-Bau, 150 GB für das vphone-Telefon. Versionen und Prüfsummen stehen in `ios/upstream.json`. Lizenzen: [NOTICE](NOTICE).
