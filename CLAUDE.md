# PureDarwin auf dem iPhone · Entwicklungsauftrag für Claude Code

Stand 22. Dezember 2026 · Zielgerät laut Nutzer iPhone 18 Pro · Entwicklung ausschließlich vom Windows-PC aus

## Ziel und Entscheidungsfreiheit

Baue eine iOS-App, die **PureDarwin ARM64 lokal bis zum bedienbaren grafischen Desktop** startet. Ich möchte einen Monitor per USB-C anschließen, eine Datei im Editor anlegen, sie im Terminal lesen und nach einem Neustart weiterbearbeiten. Das iPhone bleibt als Trackpad und Tastatur nutzbar. Ziehe ich das Kabel ab, läuft dieselbe Sitzung auf dem iPhone weiter. Externe Tastatur und Maus gehören zum Ziel.

Ich habe einen Windows-PC. Behalte GitHub Actions für die IPA und vphone-windows für automatisierte App-Tests bei. Ein eigener Mac, ein Remote-Desktop und ein Jailbreak dürfen keine Voraussetzung sein. Berichte separat, ob die App nach der Einrichtung ohne Netz, JIT oder zweiten Rechner starten kann.

**Fest stehen das Produktziel und diese Entwicklungsumgebung. Die Architektur entscheidest du.** Recherchiere vor der Umsetzung neue Releases, Quellcode, Issues, Forks und Gegenbeispiele. Ändere Reihenfolge, Engine, Grafikpfad, Testverfahren oder Paketierung, wenn ein kleiner Vergleichsversuch dafür spricht. Dokumentiere wichtige Entscheidungen in RESEARCH.md mit Datum, Link, Commit, Messung und Konsequenz. Trenne Upstream-Angaben, eigene Tests und Annahmen. Setze anschließend den besten Ansatz um. Arbeite bei Blockaden an unabhängigen Teilen weiter.

### Rollen der Projekte

| Projekt | Verwendung |
|---|---|
| [PureDarwin](https://github.com/PureDarwin/PureDarwin) | Hauptprojekt. XNU, ARM64-Userspace, Wayland und zunächst Argon. Verfolge Upstream und halte eigene Patches klein. |
| [QEMU](https://github.com/qemu/qemu) und [UTM](https://github.com/utmapp/UTM) | Erste Kandidaten für das virtuelle ARM64-Board und die iOS-Integration. Vergleiche ein vorhandenes UTM-Profil, einen schmalen Fork und eine eigene Einbindung nach Bootfähigkeit, Aufwand und Lizenz. |
| [Henge](https://github.com/Leviidev/Henge) und [Architektur](https://github.com/Leviidev/Henge/blob/main/docs/architecture.md) | Ausschließlich technische Referenz für externe Ausgabe, Touch-Gesten, Tastatur, Sitzungsverwaltung und optional JIT. Keine Henge- oder Husk-Builds in der Pipeline. |
| [vphone-windows](https://github.com/atomsprout/vphone-windows) | Automatisierte Installation und Oberflächentests der eigenen IPA auf dem Windows-PC. |

Henge orientiert sich an vmapple. PureDarwins dokumentierter ARM64-Gast erwartet QEMU virt mit UEFI. Behandle beide Maschinen als unterschiedliche Plattformen. Plane keine Apple-macOS-Installation, keine Mac-ROMs und keinen Austausch einer Henge-Festplatte als Entwicklungsbasis ein. Prüfe Lizenzen und NOTICE vor jeder Codeübernahme. Kompatibilität mit ausgewählten Mac-Anwendungen ist ein späteres Experiment pro App und Architektur.

## 1 · Zuerst den Gast unabhängig von iOS beweisen

- **13.12.2026** · [2026.12](https://puredarwin.org/handbook/release-notes/2026.12.html) und [Status](https://puredarwin.org/handbook/status.html) unterscheiden das minimale ARM64-Image und einen lokal gebauten Desktop für QEMU virt. Argon nutzt Wayland. Ein Bericht über eine funktionierende Mac-App gilt nicht automatisch für ARM64 oder iOS.
- **18.12.2026** · [v2026.12.1](https://github.com/PureDarwin/PureDarwin/releases/tag/v2026.12.1) liefert das Image unten. [Tracker](https://puredarwin.org/tracker/completed.html) zu Issue 253 dokumentiert den PCI-Fix mit 1181377be und 57bcc7cf1. QEMU mit highmem an und aus wurde geprüft, UTM selbst laut Eintrag noch nicht.
- **Versionskonflikt** · Der [Entwicklerbericht](https://puredarwin.org/news/The-Tools-Behind-a-PureDarwin-Release.html) nennt unter anderem mehrere Monitore und Videodekodierung. Der [Release-Tracker](https://puredarwin.org/tracker/releases/2026.12.1.html) ordnet Teile davon erst dem Folgezyklus zu. Prüfe Tag, Build und tatsächliche Funktion. Für einen externen Monitor genügt zunächst ein Gastbildschirm, den die iOS-App extern anzeigt.


### Linux-Referenz unter WSL2 oder GitHub Actions

1. Starte schnell mit einem geprüften Release. Die feste Vergleichsbasis ist `puredarwin-arm64-virt-minimal-2026.12.1.20261218.1115.111aea1-arm64.img.zst`. Prüfe vor dem Entpacken die zugehörige SHA-256. Verwende eine beschreibbare Kopie. Wähle das ARM64-virt-Ziel und prüfe neuere Versionen separat.
2. Prüfe Nix mit Flakes unter WSL2 oder in einem Linux-Runner. Verwende den festgelegten PureDarwin-Checkout. Die [ARM64-Dokumentation](https://puredarwin.org/handbook/targets/arm64-virt.html) nennt diese Ziele. Gleiche sie zunächst mit dem gewählten Commit ab.

```bash
nix flake show
nix build .#image-arm64-virt-minimal -o result-minimal
cp -L result-minimal/puredarwin-arm64-virt-minimal.img ./test-minimal.img
chmod u+w ./test-minimal.img
PUREDARWIN_IMAGE="$PWD/test-minimal.img" nix run .#arm64-virt
```

3. Automatisiere den seriellen Test mit Zeitlimit. Warte auf eine nutzbare Shell, sende einen Befehl mit zufälligem Prüfwert und prüfe die berechnete Antwort, damit das Terminalecho keinen Erfolg vortäuscht. Erfasse Kernel und Architektur, schreibe eine Testdatei, fahre sauber herunter und prüfe sie nach dem Neustart derselben Kopie. Ein Bootlogo reicht nicht.
4. Baue anschließend `nix build .#image-arm64-virt-wayland -o result-wayland`. Ermittle die tatsächliche Image-Datei im Ergebnis, kopiere sie beschreibbar und übergib den Pfad explizit mit PUREDARWIN_IMAGE. Aktiviere eine lokal verfügbare sichtbare Ausgabe oder verwende für CI eine Framebuffer-Aufnahme. Verifiziere Desktop, Terminalfenster und eingegebenen Text. Vergleiche mit [Upstream-Testwerkzeugen](https://puredarwin.org/news/The-Tools-Behind-a-PureDarwin-Release.html). Behandle Shell und Desktop als getrennte Ergebnisse.
5. Lege Image-Hash, Firmware-Version, QEMU-Version, virtuelle Geräte, Speicher und Bootlog in einem Manifest ab. Die [Referenz](https://puredarwin.org/handbook/images/running.html) nutzt virt, GICv3, neoverse-n2, AAVMF mit getrennten Variablen, virtio-blk-pci, ramfb, xHCI, Tastatur und Maus. Beginne unter Linux mit vier vCPUs und 4096 MiB. Ermittle das iOS-Budget später durch Messung.

## 2 · Früh auf dem iPhone testen und die App entwickeln

- Übertrage das bekannte Profil zunächst auf UTM SE, sofern die benötigten Geräte wählbar sind. Protokolliere fehlende Optionen. Teste das Minimalimage auf dem Telefon, bevor du den Desktop optimierst. Der Interpreter ohne JIT ist ein Machbarkeitstest. Prüfe schnellere unterstützte Betriebsarten separat. Setze weder Hypervisorzugriff noch bestimmte Entitlements voraus.
- Bei stiller Konsole zuerst UART, AAVMF und CPU prüfen. Das Handbuch warnt vor einem frühen Abbruch mit CPU max. Bei nicht erkannter Root-Disk prüfe PCI, highmem, pd-ecam und VirtIO-Transport. Bei einer funktionierenden Shell mit schwarzem Bildschirm prüfe zuerst Image-Typ, sichtbares Display und Framebuffer.
- Entwickle die eigene IPA schrittweise. Erster Teststand mit Image-Auswahl, Prüfsummenprüfung, Profilanzeige und verständlicher Fehlerdiagnose. Danach echte serielle Konsole, kontrolliertes Starten und Stoppen, persistenter Datenträger, Desktop und Eingaben. Ein UTM-Profil ist ein Zwischenstand. Übernimm vorhandene Implementierungen, wenn sie das Ziel schneller und wartbar erfüllen.
- Bevorzuge zunächst eine kleine IPA mit separat importierbarem PureDarwin-Image. Ein gemeinsames Paket ist möglich, wenn Größe, Lizenzen und Updates dafür sprechen. Der Import darf bestehende Benutzerdaten nie still ersetzen. Halte Basisimage, beschreibbare Sitzung und UEFI-Variablen getrennt. Teste beschädigte Downloads, zu wenig Speicher und Abbruch beim Import.
- Für USB-C genügt zunächst ein virtueller Gastbildschirm. Verschiebe seine Ausgabe zwischen interner und externer iOS-Szene. Die VM muss unabhängig von beiden Fenstern weiterleben. Prüfe [Apples Anforderungen an externe Szenen](https://developer.apple.com/documentation/uikit/uiscenesession/role-swift.struct/windowexternaldisplaynoninteractive) für das tatsächliche iOS. Teste Fokusverlust, Skalierung, Randbereiche, Tastenzustände und Rückkehr zum internen Display.
- Messe Bootzeit, Speichermaximum, Eingabeverzögerung und Temperaturverhalten. Vergleiche Änderungen einzeln. Die Grafikkarte beschleunigt gegebenenfalls den Windows-Test. Daraus folgt keine Leistungsprognose für den iPhone-Gast.

## 3 · Reproduzierbare Builds und automatisierte Tests

### A · Einmalige Einrichtung auf Windows

- Erstelle eine kurze Anleitung in README.md und ein wiederholt ausführbares `scripts/doctor.ps1`. Prüfe Windows-Version, freien Speicher, NVIDIA-Treiber, Vulkan-Erweiterung `VK_EXT_external_memory_host`, Git, gh-Anmeldung, Python und vphone-Version. Ein lokales Xcode darf der Check nie verlangen.
- Nutze die [offizielle Installation](https://github.com/atomsprout/vphone-windows/blob/main/docs/guide/install.md) und die [Systemanforderungen](https://github.com/atomsprout/vphone-windows/blob/main/docs/guide/requirements.md). Der PC hat ausreichend RAM für den dokumentierten Startwert von 8 GB Gast-RAM. Lass die CPU-Zuteilung zunächst auf Automatik. Genau diese Ryzen/RTX-Kombination ist unbestätigt. Prüfe zuerst Home-Bildschirm, Screenshot und Neustart vor Installation unserer App.
- Lege ein separates, leeres Testtelefon an. Beginne mit der dokumentierten Kombination iPhone 16 (iPhone17,3) und iOS 27.0.1, sofern verfügbar. iOS ist separat erforderlich. Nutze rechtmäßig verfügbare lokale Ressourcen. Halte den Telefonordner außerhalb des Repositories. Keine echten Konten im Gast. Lege eine saubere Ausgangskopie bei ausgeschalteter VM an.
- Dokumentiere eine lokale Konfigurationsdatei mit Pfad zu vphone, Testtelefon und Ausgabeordner. Versioniere nur ein Beispiel. Prüfe die Automatisierung zuerst mit einer einfachen, bekannten Kontroll-App oder einem früheren geprüften Build. Damit kannst du später Fehler der Testumgebung von eigenen Änderungen unterscheiden.

### B · GitHub Actions mit getrennten Linux- und Apple-Builds

**Linux** · Erstelle einen Gast-Workflow für Nix, die beiden Image-Ziele und die QEMU-Tests aus Abschnitt 1. Verwende bei knappen Ressourcen einen geprüften Release für den schnellen Test und baue das Wayland-Image separat unter WSL2. Plane den großen Build manuell oder bei Änderungen am Gast ein. Cache nur nachvollziehbare Abhängigkeiten. Dokumentiere Speicher-, Zeit- und Kostenbedarf. Speichere Manifest, Hash und Testberichte. Übertrage Images nur, wenn Größe und Lizenzen es zulassen.

**iOS** · Entkopple den App-Build vom langen Image-Build. Halte kompatible Gastprofile und Image-Hashes in einer versionierten Datei. Nutze kleine lokale Testdaten für Importtests. Weise bei der Endabnahme beide Revisionen nach.

Implementiere `.github/workflows/build-ipa.yml` und `scripts/build-ios.sh` im Projekt. Nutze ein privates Repository, sofern vorhanden und autorisiert. Prüfe vor dem Start verfügbare Actions-Minuten und Kosten. Verwende zunächst manuelle Auslösung per `workflow_dispatch` auf einem geprüften Branch. Dokumentiere, dass dieser Workflow dafür auf dem Standardbranch vorhanden sein muss. Keine automatische Veröffentlichung.

1. Nutze `runs-on: xcode-27` gemäß [GitHub](https://blog.github.com/changelog/2026-10-15-xcode-27-runner-image-generally-available/). Prüfe Verfügbarkeit, `uname -m`, `xcodebuild -version` und `xcrun --sdk iphoneos --show-sdk-version`. Bei Änderungen wähle ein nachweislich kompatibles gehostetes Image. Setze ein Zeitlimit und `permissions: contents: read`. Fixiere verwendete Actions auf geprüfte Commit-SHAs.
2. Checke den festgelegten Projektstand mit erforderlichen Submodulen aus. Fixiere Engine, iOS-Abhängigkeiten und lokale Patches. Ermittle das echte Xcode-Projekt oder Workspace und die verfügbaren Schemes. Nutze den dokumentierten Buildweg der gewählten Engine und teste zunächst einen sauberen Build ohne Cache. Führe automatisierte Tests für Image-Import, Profile, Eingaben und Sitzungswechsel aus. Erfasse fehlende Toolchains und Testfehler separat.
3. Verwende den zum gewählten Projekt passenden IPA-Paketweg für physische ARM64-iOS-Geräte. Prüfe das tatsächliche Ergebnis des Paketierungsskripts. Keine Simulator-App, keine TIPA. Falls das Skript einen Desktop-Pfad annimmt, lege ihn im Runner an oder passe ihn minimal an. Prüfe ZIP-Integrität, genau eine Haupt-App unter `Payload/`, Info.plist, Bundle-ID, ausführbare Datei, Geräteplattform, Architektur und Signaturstatus. Bei fehlender IPA sofort fehlschlagen.
4. Speichere mit [upload-artifact](https://github.com/actions/upload-artifact) ein eindeutig benanntes Artefakt pro Commit und Durchlauf mit `PureDarwinPhone.ipa`, Prüfsumme, `build.json` und bereinigten Testresultaten. Protokolliere Projekt-SHA, Engine-SHA und Gastprofil, Xcode, SDK und Bundle-ID. Kurze Aufbewahrung, etwa sieben Tage. Keine Apple-Zugangsdaten, Signierschlüssel, Firmware oder VM-Images auf dem Runner hinterlegen.
5. Signiere erst zur Geräteinstallation über [SideStore unter Windows](https://docs.sidestore.io/docs/installation/prerequisites). Prüfe, welche Berechtigungen nach dem Signieren tatsächlich vorhanden sind. Halte ursprünglichen Hash und nachträgliche Signierung getrennt fest. Für eine lokal neu signierte App gilt der ursprüngliche Dateihash nicht mehr.

### C · Automatischer Test auf meinem PC

Implementiere `scripts/test-vphone.ps1` und `scripts/run.ps1`. Gewünschter Aufruf nach einmaliger Einrichtung aus dem Projektordner

```powershell
pwsh -File ./scripts/run.ps1 -Ref main
```

Dieser Befehl ist das zu implementierende Ziel. Er darf erst nach einem erfolgreichen Durchlauf als funktionsfähig dokumentiert werden.

1. Prüfe sauberen Git-Stand und ob der gewünschte Commit auf GitHub liegt. Keine stillen Pushes. Starte mit [gh workflow run](https://cli.github.com/manual/gh_workflow_run) den Build für den angegebenen Branch. Ordne den Lauf über eine eindeutige Auftragskennung im Run-Namen und die erwartete SHA zu. Warte mit `gh run watch RUN_ID --exit-status`. Lade mit `gh run download RUN_ID` nur das zugehörige Artefakt in einen neuen Ordner. Prüfe SHA und Dateihash vor Installation. Niemals pauschal den letzten erfolgreichen Build nehmen.
2. Verwende die [dokumentierte Kommandozeile](https://github.com/atomsprout/vphone-windows/blob/main/docs/command-line.md) der installierten Version. Starte das konfigurierte Testtelefon oder verwende die passende laufende Instanz. Prüfe Identität und Bereitschaft mit Zeitlimit. Benutze nur lokal erreichbare Steuerdienste. Ein dauerhaft registrierter GitHub-Runner auf dem privaten PC ist unnötig.
3. Lies die Bundle-ID aus der Info.plist der IPA, auch bei binärem Format. Im Verzeichnis des mitgelieferten Clients sind dies die Ausgangsbefehle. Übergib absolute Pfade und prüfe jeden Exitcode.

```powershell
python vphoned.py methods
python vphoned.py unlock
python vphoned.py screenshot "$OutDir/before.jpg"
python vphoned.py install "$IpaPath" --launch "$BundleId"
python vphoned.py apps
python vphoned.py screenshot "$OutDir/after.jpg"
```

4. Warte nach Start per wiederholter Prüfung auf eine bekannte Ansicht. Prüfe exakte Bundle-ID in der App-Liste, sichtbare Startansicht der eigenen App über stabile Textmerkmale oder Bildvergleich und erneut nach 30 Sekunden, ob die App noch im Vordergrund ist. Kalibriere anhand eines geprüften Referenzbuilds bei fester Sprache und Auflösung. Ein schwarzes Bild, der Home-Bildschirm oder ein Dialog allein reichen nicht. Nutze Prozessstatus und Logs, sofern die ermittelten Methoden sie bereitstellen. Melde unbekannte Dialoge als blockiert. Erfinde keine Tap- oder RPC-Befehle.
5. Erzeuge `reports/<run-id>/result.json`, JUnit-XML und lokale Screenshots. Trenne Build, VM-Start, Installation, App-Start, Oberfläche und Stabilität. Verwende PASS, FAIL, BLOCKED und SKIPPED mit Grund und Dauer. Der Prozess liefert nur bei allen bestandenen Pflichtprüfungen Exitcode 0. Bei Fehlern Diagnose sichern, nur selbst gestartete Instanzen beenden und keine persönlichen Daten löschen.
6. Implementiere einen lokalen Modus mit vorhandener IPA, damit eine VM-Störung keinen weiteren macOS-Build kostet. Teste den Testcode auch mit falscher Prüfsumme, nicht erreichbarer VM und Home-Screenshot. Diese Fälle dürfen nie grün werden. Halte die Hintergrunddienste und Testdaten lokal.


**Testgrenzen** · Prüfe in vphone bevorzugt App-Start, Profilwahl, Importdialog und Fehlermeldungen mit kleinen Testdateien. Verwende nur tatsächlich verfügbare Automatisierungsschnittstellen. Kennzeichne simulierte Daten. Ein vollständiger PureDarwin-Start innerhalb des virtuellen iPhones bleibt optional. Ein bestandener UI-Test ersetzt weder den QEMU-Gasttest noch den Gerätetest. Trenne im Gesamtbericht die Ergebnisse von Linux, vphone und iPhone.

## 4 · Wann das Ergebnis fertig ist

Führe die Tests auf dem tatsächlichen iPhone aus. Die folgenden Wiederholungen sind vorgeschlagene Prüfziele. Begründe Abweichungen. Markiere jedes Ergebnis als bestanden, fehlgeschlagen oder ungeprüft.

| Test | Nachweis |
|---|---|
| Lokaler Start | Drei getrennte Starts bis zum interaktiven Desktop. Zeiten, Gastversion und eventuelle externe Starthilfe nennen. |
| USB-C | Ein Start mit angeschlossenem Monitor und fünf Wechsel im Betrieb ohne Sitzungsverlust. Extern Gastbild, intern Steuerung. |
| Eingabe | Tippen von äöüß und @, Kopieren und Einfügen innerhalb des Gasts, Rechtsklick, Ziehen und Scrollen. Touch, Tastatur und Maus einzeln bewerten. |
| Dauerbetrieb | 30 Minuten Dateimanager, Editor und Terminal. Abbrüche, thermischen Zustand, Speichermaximum und Reaktionszeiten soweit messbar dokumentieren. |
| Daten | Testdatei nach Neustart unverändert. Verhalten nach Sperren und Entsperren sowie bei App-Wechsel separat prüfen. |
| Unabhängigkeit | Laufende Arbeit ohne Netz und ohne Remote-Host demonstrieren. Offline-Kaltstart als eigenen Test ausweisen. |

## 5 · Übergabe an mich

Liefere eine kurze deutsche Anleitung vom frischen Checkout bis zur ersten Sitzung, genaue Versionen, erforderliche Geräte, Speicherbedarf, wiederkehrende Startschritte und Rückweg zur unveränderten Version. Ergänze reproduzierbare Build- und Testbefehle, Änderungen als Git-Diff oder lokale Commits, Testprotokoll und bekannte Grenzen. Falls technisch und lizenzrechtlich möglich, liefere die gebaute IPA, das geprüfte PureDarwin-Image oder dessen reproduzierbaren Buildweg sowie das passende Profil. Beachte die Lizenzen und Herkunftshinweise jedes übernommenen Projekts.

Keine privaten Schlüssel, Pairing-Dateien, Kontodaten oder Gerätekennungen in Git oder Logs. Keine Veröffentlichung, kostenpflichtigen Dienste oder irreversiblen Geräteänderungen ohne meine Zustimmung. Fehlt Hardware, liefere alle unabhängig ausführbaren Arbeiten und genau den nächsten Gerätetest mit erwartetem Ergebnis.

**Beginne jetzt.** Aktualisiere die Recherche und starte den kleinsten reproduzierbaren PureDarwin-Bootversuch. Baue parallel dazu die unabhängigen App-Tests auf, soweit möglich. Liefere ausführbare Skripte und Workflows. Berichte am Ende getrennt, ob die Shell, der Wayland-Desktop, die IPA, vphone und das echte iPhone geprüft wurden. Bezeichne einen geplanten oder blockierten Test nie als bestanden.
