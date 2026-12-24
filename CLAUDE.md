# PureDarwin auf dem iPhone

Projektauftrag und Arbeitsregeln. Der ursprüngliche Text vom 22.12.2026 steht in der Git-Historie (Commit cc28dc9).
Messungen, Quellen und Entscheidungen stehen in [RESEARCH.md](RESEARCH.md), die Bedienung in [README.md](README.md).

## Ziel

Eine iOS-App startet **PureDarwin ARM64 lokal bis zum bedienbaren grafischen Desktop** auf einem iPhone 18 Pro.

- Ein Monitor an USB-C zeigt den Gast, das iPhone ist dabei Trackpad und Tastatur.
- Beim Abziehen läuft dieselbe Sitzung auf dem iPhone weiter.
- Externe Tastatur und Maus funktionieren.
- Eine Datei im Editor anlegen, im Terminal lesen und nach einem Neustart weiterbearbeiten.

Fest stehen dieses Ziel und die Umgebung: Entwicklung nur vom Windows-PC, IPA über GitHub Actions, App-Tests auf dem PC mit vphone-windows. Ein eigener Mac, ein Remote-Desktop und ein Jailbreak dürfen keine Voraussetzung sein. **Die Architektur ist frei.** Änderungen an Engine, Grafikpfad oder Testverfahren brauchen einen kleinen Vergleichsversuch und einen Eintrag in RESEARCH.md mit Datum, Link, Commit, Messung und Konsequenz.

Nicht Teil des Projekts: Apple-macOS, Mac-ROMs, Henge- oder Husk-Builds, Dekompilieren von macOS. Mac-Programme sind höchstens ein späteres Experiment.

## Regeln

- Nie einen geplanten, simulierten oder blockierten Test als bestanden bezeichnen. Upstream-Angaben, eigene Tests und Annahmen trennen.
- Ergebnisse getrennt berichten: Shell, Wayland-Desktop, IPA, Simulator, vphone, echtes iPhone. Dazu separat, ob die App ohne Netz, ohne JIT und ohne zweiten Rechner startet.
- Keine Veröffentlichung, keine kostenpflichtigen Dienste und keine irreversiblen Geräteänderungen ohne Zustimmung.
- Keine privaten Schlüssel, Pairing-Dateien, Kontodaten oder Gerätekennungen in Git oder Logs. Keine Apple-Zugangsdaten, Signierschlüssel, Firmware oder VM-Images auf dem Runner hinterlegen.
- Benutzerdaten nie still ersetzen. Basisimage, beschreibbare Sitzung und UEFI-Variablen bleiben getrennte Dateien.
- Lizenzen und NOTICE vor jeder Codeübernahme prüfen. Eigene Patches klein halten, Upstream auf Commits fixieren.
- Bei Blockaden an unabhängigen Teilen weiterarbeiten. Fehlt Hardware, den nächsten Gerätetest mit erwartetem Ergebnis genau beschreiben.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `ios/upstream.json` | Festgelegter UTM-Stand und vorgebaute Abhängigkeiten mit Prüfsummen |
| `ios/patches/`, `ios/overlay/` | Eingriffe in UTM und eigene Dateien (Startansicht, Import, Monitor-Aufteilung, Tests) |
| `ios/register_files.py` | Trägt die eigenen Dateien in das Xcode-Projekt ein |
| `scripts/prepare-ios.sh`, `build-ios.sh`, `check_ipa.py` | IPA bauen und prüfen (`se` ohne JIT, `jit` mit StikDebug) |
| `scripts/test-ios.sh` | Tests im iPhone-Simulator, auf Wunsch mit echtem Gast |
| `scripts/guest_test.py` | Serieller Gasttest in QEMU, `--devices utm` bildet die Geräte der App nach |
| `scripts/make_guest.py`, `set_boot_args.py` | Gast für die App verpacken, Boot-Argumente ändern |
| `scripts/wsl-*.sh` | PureDarwin-Images mit Nix unter WSL2 bauen |
| `.github/workflows/` | Manuell gestartete Builds und Tests |

Nicht versioniert: `.tools/` (Werkzeuge), `work/` (Images, Quellklone), `reports/` (Testergebnisse).

## Prüfungen vor einer Übergabe

1. **Gast in QEMU:** berechnete Shell-Antwort, Datei nach Neustart, sauberes Herunterfahren (ext4-Superblock), Desktop mit Terminalfenster und eingetipptem Text. Shell und Desktop sind getrennte Ergebnisse.
2. **App im Simulator:** Import mit beschädigter und abgeschnittener Datei, zu wenig Speicher, Abbruch, Zurücksetzen, Profile, Startansicht und Gaststart.
3. **IPA:** Commit und Prüfsumme gehören zum bestellten Lauf, nie pauschal den letzten erfolgreichen Build nehmen. Eine Haupt-App, Geräteplattform, ARM64, Bundle-ID, Signaturstatus.
4. **vphone:** `scripts/run.ps1 -Ref main`. Startansicht erkannt und nach 30 Sekunden noch im Vordergrund. Falsche Prüfsumme, nicht erreichbare VM und Home-Bildschirm müssen fehlschlagen. PASS, FAIL, BLOCKED und SKIPPED mit Grund und Dauer.

Das Test-iPhone bleibt leer, ohne echte Konten und außerhalb des Repositories.

## Abnahme auf dem echten iPhone

| Test | Nachweis |
|---|---|
| Lokaler Start | Drei getrennte Starts bis zum Desktop, Zeiten, Gastversion, eventuelle externe Starthilfe |
| USB-C | Start mit Monitor und fünf Wechsel im Betrieb ohne Sitzungsverlust, extern Gast, intern Steuerung |
| Eingabe | äöüß und @, Kopieren und Einfügen im Gast, Rechtsklick, Ziehen, Scrollen, je für Touch, Tastatur und Maus |
| Dauerbetrieb | 30 Minuten Dateimanager, Editor und Terminal mit Temperatur, Speichermaximum und Reaktionszeit |
| Daten | Testdatei nach Neustart unverändert, Sperren und Entsperren, App-Wechsel |
| Unabhängigkeit | Arbeit ohne Netz und ohne zweiten Rechner, Offline-Kaltstart als eigener Test |

## Übergabe

Kurze deutsche Anleitung vom frischen Checkout bis zur ersten Sitzung mit Versionen, Speicherbedarf, wiederkehrenden Startschritten und Rückweg. Dazu Build- und Testbefehle, Testprotokoll, bekannte Grenzen, die IPA und das passende Gast-Image oder dessen Buildweg.
