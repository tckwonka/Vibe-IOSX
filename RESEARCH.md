# Recherche und Entscheidungen

Jeder Eintrag trennt Upstream-Angabe, eigenen Test und Annahme.

## 24.12.2026 · Stand der Upstreams

| Projekt | Stand | Quelle |
|---|---|---|
| PureDarwin | v2026.12.1 vom 18.12.2026 | [Release](https://github.com/PureDarwin/PureDarwin/releases/tag/v2026.12.1) |
| UTM | v5.0.9-2 vom 18.11.2026, mit UTM-SE.ipa (ohne JIT) | [Release](https://github.com/utmapp/UTM/releases/tag/v5.0.9-2) |
| vphone-windows | v0.5.65 vom 23.12.2026 | [Release](https://github.com/atomsprout/vphone-windows/releases/tag/v0.5.65) |
| Henge | 0.3 vom 10.11.2026, GPL-2.0, nur Referenz | [Architektur](https://github.com/Leviidev/Henge/blob/main/docs/architecture.md) |

- Upstream: Für ARM64 virt gibt es nur `arm64-virt-minimal` als fertiges Image. Der Wayland-Desktop muss lokal mit Nix gebaut werden ([Status](https://puredarwin.org/handbook/status.html)).
- Upstream: vphone-windows braucht WSL2 zum Anlegen eines Telefons und 150 GiB freien Platz auf einem Laufwerk ([Anforderungen](https://github.com/atomsprout/vphone-windows/blob/main/docs/guide/requirements.md)).

## 24.12.2026 · Eigener Test: Minimalimage unter QEMU auf Windows

- QEMU 11.2.0 (Windows-Build 20261218) mit TCG, neoverse-n2, 4 vCPUs, 4096 MiB, mitgelieferte EDK2-Firmware.
- Image-Download entspricht der veröffentlichten SHA-256.
- Interaktive Shell nach 34,9 s und beim zweiten Start nach 34,5 s, geprüft über eine berechnete Antwort.
- `uname`: Darwin 25.5.0, xnu-12377.121.6, DEBUG_ARM64_VIRT, arm64.
- Testdatei nach dem zweiten Start derselben Kopie unverändert.
- **FAIL:** `shutdown -h now` beendet QEMU nicht innerhalb von 90 s. Ursache offen. Der zweite Start folgte deshalb auf ein hartes Beenden nach `sync`.
- Konsequenz: Der Gast läuft ohne Linux direkt unter Windows. WSL ist für den Shell-Test nicht nötig, nur für den Desktop-Build und vphone.

## 24.12.2026 · macOS herunterladen und dekompilieren: nicht verfolgt

- Geprüft: [Lizenz zu macOS Tahoe 26](https://www.apple.com/legal/sla/docs/macOSTahoe.pdf). Sie untersagt die Nutzung auf Nicht-Apple-Rechnern (Abschnitt J, Other Use Restrictions) sowie Dekompilieren und Reverse Engineering (Abschnitt N), außer soweit geltendes Recht oder Open-Source-Lizenzen es erlauben. Die Lizenz zu macOS 27 wurde nicht geprüft.
- Konsequenz: Grundlage bleiben Apples offener Quellcode und PureDarwin.

## 24.12.2026 · Sauberes Herunterfahren

- Ursache des FAIL oben: PureDarwins `shutdown` kennt nur `-h`, `-P` und `-r`, kein `now`. `shutdown -h` funktioniert. Jetzt zählt: QEMU beendet sich selbst (Exit 0) und der ext4-Superblock ist sauber (state=1, Journal geschlossen).
- Eigener Test: PASS mit 4 CPUs/2 GB und 2 CPUs/1 GB, beide Starts.

## 24.12.2026 · Anzeige: Firmware und Grafikgerät

- Eigener Test: Die UEFI-Firmware in UTM 5.0.9-2 (aus QEMU 10.0.12-utm) liefert mit `ramfb` keinen Grafikmodus. PureDarwin startet dann ohne Bild. Bestätigt am PC und mit UTMs eigenem QEMU auf einem GitHub-ARM-Runner.
- Konsequenz: Die App nimmt die EDK2-Firmware aus QEMU 11.2.0, festgelegt mit Prüfsumme in `ios/upstream.json`.
- Eigener Test: Mit `virtio-gpu-pci` läuft der Desktop mit 1280×800 und Seitenwechsel, zeigt aber keine Bootmeldungen. Mit `ramfb` sind es 800×600 mit Textkonsole.
- Konsequenz: Desktop-Profil mit `virtio-gpu-pci`, Konsolen-Profil mit `ramfb`.

## 24.12.2026 · Desktop-Image

- Gebaut aus PureDarwin 2026.12.1 (Commit 111aea1a) mit Nix unter WSL2, `scripts/phone-image.nix`: ohne Wine, Compiler und Klangbibliothek, deutsche Sprache und Tastatur, RELEASE-Kernel (Shell nach rund 35 s statt 43,6 s mit DEBUG).
- Fehlversuch: Ohne LLVM stürzt das Anmeldefenster ab, weil Mesa `libLLVM.dylib` lädt. LLVM bleibt drin.
- Eigener Patch (`scripts/guest-patches`): Die Programme setzen Tottasten nicht zusammen, die Zeichen ~, ^ und Gravis kamen nicht an. Jetzt gilt die deutsche Mac-Belegung ohne Tottasten.
- **Abnahme in QEMU auf dem PC: PASS** (`scripts/desktop_test.py --german`, Image `92462f82…1555`): Anmeldebild nach 71 s, Desktop nach Passwortvergabe, Datei in nano mit Umlauten, @, €, Klammern und den übrigen Sonderzeichen byteweise gleich, Ausschalten über das Menü, zweiter Start, Datei ergänzt und nach dem Ausschalten im Dateisystem gefunden. Nach der Anmeldung sind bei 2 GB rund 1,2 GB frei.
- Dieselbe Abnahme mit dem verpackten Image `51acf133…518b`: PASS auch mit 1,5 GB und mit 1 GB Speicher. Mit 1 GB bleiben nur rund 190 MB frei, die App bleibt bei 2 GB.
- Von Hand über QEMU-Eingaben geprüft, an Bildern abgelesen: Texteditor mit „Grüße @“, Kopieren und Einfügen mit Befehl+C und Befehl+V, Rechtsklickmenü und Mausrad gehen.
- Gefunden und behoben: Fenster folgten beim Ziehen nur der ersten Bewegung. Der Gast führte einen gemeinsamen Tastenzustand für Tablet und Maus, UTM gibt ihm beide Geräte. Jede Bewegung wirkte wie Loslassen (`guest-patches/0002`).
- Gefunden und behoben: Die Uhr stand auf UTC, weil dem ARM-Image die Zeitzonendaten fehlten (`0003`, jetzt Europe/Berlin).
- **Zweite Fassung, Image `7bfc8de6…a2a2`, verpackt `c88142f3…f55c` (516 MB): komplette Abnahme PASS** mit 2 GB, zusätzlich mit Fensterziehen (+240/-128 Punkte wie erwartet) und Zeitzone CET. Anmeldebild nach 65 s, zweiter Start nach 71 s am Desktop.
- Das offizielle ARM64-Image für das ThinkPad X13s startet in QEMU nicht (Kernel bleibt sofort stehen) und taugt nicht als Ersatz.

## 24.12.2026 · Anhalten und Fortsetzen

- Upstream: UTM speichert die laufende Sitzung mit `savevm`, sobald die App in den Hintergrund geht oder pausiert wird, und lädt sie beim nächsten Start.
- Eigener Test in QEMU (`scripts/resume_test.py`): speichern 4 s, nach dem Neustart von QEMU antwortet die Shell nach 2,4 s. Offener Editor, Shell-Variable und Datei sind da, Ausschalten ist sauber. Zum Vergleich: Kaltstart bis zum Desktop 71 bis 89 s.
- Problem: Die Uhr im Gast blieb um die Pause zurück. Korrektur `guest-patches/0004`: Der Plattformtreiber vergleicht alle 5 s mit der Hardware-Uhr. Danach gemessen: 0 bis 2 s Abweichung.
- Eigener Test in der App (iPhone-Simulator, ohne JIT, Minimalimage, Lauf 51498753131): in den Hintergrund, App beendet, „Fortsetzen“ gedrückt, die alte Ausgabe steht nach 30 s noch da: PASS.
- Speicherbedarf: Der Zustand liegt in der Datei der UEFI-Variablen und braucht am PC 1,7 GB, im Simulator 2,0 GB.
- Konsequenz: Die Startansicht zeigt „Fortsetzen“, wenn eine Sitzung gespeichert ist. Im Alltag ersetzt das den langen Start.

## 24.12.2026 · Tastatur der App

- Upstream: UTMs Bildschirmtastatur kennt nur US und Spanisch. Mit deutschem Gast wären y/z vertauscht und Umlaute verloren.
- Konsequenz: eigene Tabelle `PDGermanKeys.h`, umschaltbar in der Startansicht. Der Desktop-Test tippt mit genau dieser Tabelle.

## 24.12.2026 · Leistung

Kleines RELEASE-Image, `guest_test.py --bench`. „fork_50“ sind 50 Programmstarts. Der Wert schwankt am selben PC je nach Last zwischen 10,5 und 16 s, Unterschiede darunter zählen nicht.

| Versuch | Shell | 100.000 Schleifen | fork_50 | Konsequenz |
|---|---|---|---|---|
| PC, QEMU 11.2, JIT | 26,5 s | 1,8 s | 10,5 bis 15 s | Vergleichswert |
| dyld shared cache für ARM64 (eigene Anpassung) | 26,3 s | 2,2 s | 14,7 s gegen 15,0 s | kein Gewinn, nicht verwendet |
| cortex-a76 / neoverse-n2 mit pauth-impdef | 26,7 / 26,3 s | 1,9 / 1,9 s | 15,8 / 16,4 s | kein Gewinn |
| 1 / 2 / 4 CPUs | 31,1 / 26,7 / 26,7 s | 2,0 / 1,9 / 2,1 s | 13,9 / 12,1 / 13,2 s | 4 bleibt, 2 reicht |
| vphones optimiertes QEMU gegen QEMU 10.2.1 (WSL, gleichzeitig) | 27,3 / 29,2 s | 1,6 / 2,0 s | 25,1 / 25,3 s | Schleifen 20 % schneller, Programmstarts gleich; nicht übernommen |
| GitHub-ARM (2 CPUs), UTMs QEMU mit JIT, DEBUG-Kernel | 65,0 s | 4,0 s | 104 s | nur mit anderen DEBUG-Läufen vergleichbar |

- Stichproben des Programmzählers beim Starten von Programmen: 41 % Benutzercode, der Rest verteilt auf Ausnahmen, Seitentabellen und Zeitabfragen. Ein einzelner Engpass ist nicht zu sehen.
- Ohne JIT (TCTI), Minimalimage im Simulator auf GitHub: Eingabezeile nach 170 bis 220 s, mit JIT auf derselben Art Rechner nach 50 bis 110 s. Die Zeiten sind aus Bildern im Abstand von 10 s abgelesen und schwanken je Lauf.
- Offen: Messung auf dem iPhone.

## 24.12.2026 · App im Simulator

- Das leere Bild beim ersten Oberflächentest kam vom Testablauf: Die Einzeltests starten die App ohne Fenster, iOS merkt sich das. Bei neun direkten Starts erschien die Startansicht immer. Jetzt läuft der Oberflächentest zuerst: PASS (Lauf 51479414567).
- Der Gasttest dieses Laufs war grün, obwohl das Bild schwarz war. Er prüft jetzt die Bildpunkte und tippt auf der Bildschirmtastatur.
- PureDarwin zeigt seine Textkonsole in der App. Die Eingabezeile stand nach rund 50 s (Lauf 51486707343) und 110 s (Lauf 51484713323) im Bild, abgelesen an Fotos im 10-Sekunden-Takt (Mac-Runner, mit JIT, DEBUG-Kernel).
- Lauf 51484713323 war grün, obwohl der Gast beim Öffnen der Tastatur neu gestartet hatte. Der Test sah nur ein geändertes Bild. Wahrscheinliche Ursache (Schluss aus dem Kommentar im PureDarwin-Quelltext, kein Panic-Text gesehen): Das offizielle Image bricht ab, wenn eine CPU unter Last eine Sperre zu lange hält. Seit `slto_us` und `tlto_us` auf 10 s stehen, trat es in einem Lauf nicht mehr auf. Das eigene Desktop-Image hat diese Werte schon.
- **Tippen in der App: bestanden nach Augenschein** (Lauf 51486707343). `id` auf der iPhone-Bildschirmtastatur getippt, Antwort `uid=0(root) …` im Bild. Der Lauf selbst ist rot, weil die automatische Texterkennung auf dem Runner ausfiel. Sie ist seitdem ersetzt.
- Automatische Textprüfung: Tippen und Fortsetzen nach dem Beenden der App PASS ohne JIT (Lauf 51501471246) und mit JIT (Lauf 51502680879).
- **Monitor an- und abstecken: FAIL, 2 von 5 Wechseln** (Lauf 51502680879, Commit d52a020). `simctl io screenConfig --display=external` schaltet den zweiten Bildschirm. In den Wechseln 2, 4 und 5 fand die Texterkennung den Gast nicht auf dem Monitor; das angesehene Bild aus Wechsel 2 war schwarz. Nach jedem Abstecken stand dieselbe Sitzung auf dem iPhone. Vermutete Ursache aus dem Quelltext: Das alte Monitorfenster meldet sich erst ab, wenn das neue schon angemeldet ist. Korrektur in Commit 3ddeeec.
- Monitor nach der Korrektur (Lauf 51552623268, mit JIT): **automatisch FAIL, an den Bildern 4 von 5 Wechseln gut.** In den Wechseln 2 bis 5 zeigt der Monitor den Gast und das iPhone das Trackpad, die Bilder sind bytegleich. Im ersten Wechsel blieb der Monitor nach 12 s schwarz und der Gast auf dem iPhone. Ob er nur langsamer kommt, ist offen. Tippen und Fortsetzen sind in diesem Lauf ebenfalls FAIL: Der Test tippte in eine Pause des Starts hinein, bevor die Eingabezeile da war, deshalb fehlte der gesuchte Text überall. Der Test wartet jetzt auf die Eingabezeile und misst, wann das Bild auf dem Monitor erscheint.
- Lauf 51560459418 (mit JIT): Tippen PASS. **Fortsetzen und Monitor automatisch FAIL**, weil der Gast neu startete: beim Start mehrfach und noch einmal nach dem Fortsetzen. An den Bildern stand der Gast in allen fünf Wechseln auf dem Monitor und das Trackpad auf dem iPhone. Vermutete Ursache der Neustarts: Die Texterkennung lief dauernd mit und nahm dem Gast auf dem Rechner mit drei Kernen die Zeit. Sie läuft jetzt nur noch einmal je ruhigem Bild. Bestätigt ist das erst mit dem nächsten Lauf.
- Austausch in der App: Der Einzeltest mit echter Anfrage an den Dienst ist PASS, mit und ohne JIT (Läufe 51560459418 und 51565776923). Die Bedienung in der Startansicht ist noch nicht geprüft.
- Lauf 51573513118 (Commit e80237f, mit JIT): **FAIL, ohne Aussage über den Monitor.** Aus dem Tippen auf den Tastaturknopf wurde auf dem ausgelasteten Rechner ein langes Drücken, es öffnete sich das Menü der Tastenkürzel. Damit gab es keine gespeicherte Sitzung und keinen Monitor-Teil. Der erste Start der App brauchte dort länger, als XCTest wartet. Der Test schließt das Menü jetzt und tippt erneut, und die App wird vorab einmal gestartet.
- Neu im selben Lauf: Der Kopplungsbefehl wird in der Startansicht kopiert und über die Einfügetaste in den Gast geschrieben. Das Konsolen-Image hat weder `curl` noch Netz (eigener Test am PC), deshalb zählt dort nur, dass der Befehl unverändert ankommt und ausgeführt wird. Den Rest der Kopplung deckt der Test mit dem Desktop-Image am PC ab.
- IPAs von Commit e80237f: `se` Lauf 51578404989, `jit` Lauf 51573526841. Prüfsumme und Aufbau geprüft.
- **vphone mit der `se`-IPA aus Lauf 51578404989: PASS.** Installieren, Startansicht nach 18 s, nach 30 s noch vorn, Gegenprobe mit dem Home-Bildschirm. Gaststart wurde dabei nicht wiederholt. Der Anlauf davor war BLOCKED, weil sich der Sperrbildschirm kurz nach dem Hochfahren nicht öffnen ließ; der Test wartet jetzt darauf.
- **Lauf 51583846668 (Commit 22d1d2d, mit JIT): Tippen PASS, Fortsetzen PASS, Monitor PASS mit 5 von 5 Wechseln.** Bild auf dem Monitor nach 26, 18, 6, 4 und 4 Sekunden, dabei das Trackpad auf dem iPhone und nach dem Abstecken dieselbe Sitzung. **Einfügen FAIL:** Vom Kopplungsbefehl kam nur gut die Hälfte der Zeichen an.
- Ursache des Einfügens, am PC nachgestellt: QEMU hebt nur 16 USB-Tastenereignisse auf und verwirft weitere, wenn der Gast langsam ist. UTM tippt alle 51 ms ein Zeichen. Mit einem auf einen Prozessorkern gebremsten Gast ging der alte Befehl verloren, ungebremst nicht. Dabei kann auch die Umschalttaste hängen bleiben.
- Korrektur: Texte über vier Zeichen mit 100 ms Pause je Ereignis, alles über eine Warteschlange, und ein kurzer Kopplungsbefehl mit sechsstelligem Code (eine Stunde, höchstens fünf Fehlversuche) statt des langen Geheimnisses. **Gebremster Gast am PC: dreimal PASS** (kurz 12 s, lang 24 s). Noch stärker gebremst stürzte der Gast selbst ab, darüber gibt es keine Aussage.
- Folge: Längere Texte dauern beim Einfügen rund eine Drittelsekunde je Zeichen. Dafür ist die Dateiübertragung der bessere Weg.
- Kurzer Kopplungsbefehl im Desktop-Image am PC: PASS (Koppeln, Holen, Senden, Text, falsches Geheimnis).
- Korrigierte IPAs vom Commit ee983c8 (ohne JIT Lauf 51593909400, mit JIT Lauf 51593913675), Prüfsummen geprüft. **vphone, ohne JIT: PASS** für Installieren, Startansicht (17 s), nach 30 s vorn und Gegenprobe Home-Bildschirm. Ohne Gaststart.
- **Lauf 51615258272 (Commit 6621aba, App-Code wie ee983c8, mit JIT): alles PASS.** Tippen, Einfügen des Kopplungsbefehls, Fortsetzen und Monitor mit 5 von 5 Wechseln, Bild nach 10, 4, 9, 5 und 7 Sekunden. Geprüft mit dem Konsolen-Image, nicht mit dem Desktop. Fünf Anläufe davor endeten ohne freien Mac.
- Zwei Anläufe davor endeten nach 15 Minuten ohne Rechner („job was not acquired by Runner“). Linux-Rechner starteten sofort.
- Der Desktop wurde noch nicht in der App getestet: Es gibt kein offizielles ARM64-Desktop-Image, und eigene VM-Images kommen nicht auf den Runner.

## 24.12.2026 · vphone

- Sieben Versuche, das Telefon anzulegen: sechs brachen beim Aufspielen mit „Could not read data (-256)“ ab. In den Fehlversuchen lief daneben eine zweite WSL-Umgebung, deren Ende mit den Abbrüchen zusammenfiel. Ohne sie kam der siebte Versuch erstmals über diese Stelle hinaus.
- Upstream: vphone nutzt Apples iOS-Firmware in QEMU. Das widerspricht nach Angabe des Projekts Apples iOS-Lizenz. Firmware und Telefonordner bleiben außerhalb des Repositories.
- App auf dem Telefon (iOS 27.0.1, IPA aus Lauf 51485428771): Installation 39 s, Startansicht nach 14 s, nach 30 s noch im Vordergrund, Gegenprobe Home-Bildschirm: PASS. Vorher muss die erste Einrichtung des Telefons durch sein (rund 6 Minuten), und die automatische Sperre muss aus sein.
- Desktop in der App auf dem Telefon (IPA aus Lauf 51501365814, ohne JIT): Die App lief 32 Minuten mit rund 330 % CPU, das Bild blieb schwarz. **Desktop damit nicht nachgewiesen.** Das Skript meldete dafür PASS; ein durchgehend schwarzes Bild zählt jetzt als BLOCKED. Die Sitzungsdatei aus dem laufenden Telefon belegt aber, dass PureDarwin startet: `/var/run/utmpx` rund 6 Minuten nach dem Start, danach laufend neue Dienstprotokolle, letzter Schreibzugriff nach 33 Minuten. Das Telefon ist selbst emuliert, die Zeiten sagen nichts über ein echtes iPhone.
- **Anmeldebild des Desktops in der App auf dem Telefon erschienen** (gleiche Sitzung, iOS 27.0.1, ohne JIT, am Foto abgelesen): rund 2 Stunden 33 Minuten nach dem Start, Deutsch, volle Breite, unverzerrt. Auf dem PC braucht dasselbe Image 65 s. Die reine Wartezeit kommt aus der doppelten Emulation.
- Eingabe auf dem Telefon: gegen 07:27 Tastencodes gesendet, um 08:00 stand das erste Zeichen im Passwortfeld (am Foto abgelesen). Tasten kommen also im Desktop an. Um 11:00 standen fünf Zeichen im Feld. **Anmeldung und Desktop in der App auf dem Telefon sind damit nicht erreicht**, der Versuch wurde nach rund sechs Stunden beendet, weil er bei diesem Tempo noch viele Stunden gebraucht hätte. Für Bedienung und Geschwindigkeit taugt das doppelt emulierte Telefon nicht, das bleibt dem echten iPhone vorbehalten.

## 24.12.2026 · Text und Dateien zwischen Gast und App: Machbarkeit

- Ausgangslage aus dem Quelltext: Die Einfügen-Taste der App tippt Text der iPhone-Zwischenablage in den Gast. Der Rückweg und Dateien fehlen. Für UTMs gemeinsame Zwischenablage und Ordnerfreigabe wurde im PureDarwin-Quelltext kein Gegenstück gefunden (SPICE-Agent, virtio-9p, WebDAV).
- **Eigener Test am PC: PASS.** Das Desktop-Image erreicht unter `10.0.2.2` einen Dienst, der nur auf `127.0.0.1` des Wirts lauscht. 5 MB geholt in 1,2 s und gesendet in 1,8 s, beide Male bytegleich, Text mit Umlauten ebenfalls. `curl` ist im Image.
- Konsequenz: Der Austausch läuft über einen kleinen Dienst in der App und braucht keine neuen Treiber im Gast. Auf dem iPhone können andere Apps denselben lokalen Port erreichen, deshalb braucht jede Anfrage ein Geheimnis je Sitzung. In der App noch nicht gebaut und nicht getestet.
- Umsetzung: `PureDarwinExchange.swift`, nur Foundation und Sockets, lauscht auf `127.0.0.1:48620`, 128-Bit-Geheimnis im Pfad. Der Gast bekommt das Kommando `iphone` über einen einmal eingefügten Befehl, ein neues Image ist nicht nötig.
- **Eigener Test am PC: PASS.** Derselbe Swift-Code unter Linux (Swift 6.4.4): Geheimnis, Pfad-Tricks, Verweise, Abbruch und zwölf gleichzeitige Übertragungen (`scripts/exchange_test.py`). Mit dem Desktop-Image in QEMU: Koppeln, 3 MB in beide Richtungen bytegleich, Umlaute in Name und Text (`scripts/exchange_guest_test.py`).
- **Noch nicht getestet:** Startansicht, Einfügen des Befehls über die App und iPhone-Zwischenablage. Die Übertragung in eine grafische Zwischenablage des Desktops fehlt.

## 24.12.2026 · Installation auf iOS 27.2.1 mit kostenloser Apple-ID

- LocalDevVPN ist nicht mehr im App Store, der Autor plant keinen anderen Vertriebsweg ([Issue 42](https://github.com/jkcoxson/LocalDevVPN/issues/42)). Die Suche im deutschen App Store findet die App nicht. Damit lässt sich SideStore auf dem üblichen Weg nicht neu einrichten.
- iloader installiert laut [README](https://github.com/nab138/iloader) jede IPA direkt über das Kabel, ohne SideStore und VPN.
- Mit der Bibliothek 0.5.2 scheiterte iloader an UTM, weil die Hilfs-Erweiterung im Ordner `Extensions` beim Umbenennen übergangen wurde ([Issue 1223](https://github.com/nab138/iloader/issues/1223), [1482](https://github.com/nab138/iloader/issues/1482)). Unsere IPA enthält dieselbe Erweiterung. Behoben am 03.12.2026 ([isideload 34](https://github.com/nab138/isideload/pull/34)), iloader 2.4.5 verlangt Version 0.6.3. Es beantragt auch das höhere Speicherlimit.
- Unsere Einrichtung und das Fortsetzen brauchen die Erweiterung laut Quelltext nicht.
- **Nur gelesen, nicht getestet:** Eine Installation mit iloader auf einem echten iPhone steht aus. Offene Meldungen vom Dezember nennen Anmeldefehler in iloader.
- Folge für das Ziel ohne PC: Das wöchentliche Erneuern braucht mit kostenlosem Konto derzeit einen PC oder den ungetesteten WireGuard-Weg.

## 24.12.2026 · Schnellstart: PureDarwin schon hochgefahren mitliefern

- Ausgangslage: Der Kaltstart ist der langsamste Teil. UTM kann eine angehaltene Sitzung laden, also lässt sich ein schon hochgefahrener Gast mitliefern.
- Der Zustand passt nur zur gleichen QEMU-Version und zu denselben Geräten auf denselben PCI-Plätzen. Deshalb entstand er mit QEMU 10.0.12-utm (Quelle wie in UTM 5.0.9-2, unter WSL gebaut) und mit der Gerätereihenfolge, die UTM erzeugt. `scripts/guest_test.py --devices utm` hatte bis dahin eine andere Reihenfolge und ist korrigiert, ein Unit-Test hält sie jetzt fest.
- **Eigene Messung am PC, gleiche QEMU-Version:** Anmeldebild kalt nach 135 bis 227 s, mit Zustand nach 8,0 bis 8,4 s. (Mit QEMU 11.2 für Windows: 92 gegen 8 s.)
- Größe: Freier Speicher im Gast wird vor dem Sichern genullt. Der Zustand schrumpft so von 1524 auf 617 MB, gepackt (xz) auf 76 MB. Das Image wächst von 516 auf 592 MB.
- Sicherheit: Der Gast erzeugt beim ersten Start SSH-Schlüssel. `scripts/make_state.py` beendet den Dienst und löscht sie, beim nächsten normalen Start entstehen eigene. Zwei Ladungen desselben Zustands lieferten verschiedene Zufallszahlen. Einen Treiber für das virtio-Zufallsgerät habe ich im PureDarwin-Quelltext nicht gefunden, die Zufallszahlen laufen nach dem Laden also nur über Zeitmessungen auseinander. Gleich bleibt bei allen die `machine-id`.
- **Desktop-Test ab dem Zustand am PC: alles PASS** (`scripts/desktop_test.py --state`): Passwort festlegen, Desktop, Editor mit Umlauten, Fenster ziehen, Ausschalten mit sauberem Dateisystem, danach Kaltstart und Datei nach Neustart.
- Umsetzung: Sitzung und UEFI-Variablen mit Zustand hängen gepackt hinter dem Image in derselben Datei, die Prüfsumme deckt beides ab. Die App packt sie beim Einrichten und beim Zurücksetzen aus. Lässt sich der Zustand nicht laden, startet der nächste Versuch normal.
- Zum Stand des 24.12. war das Laden in der App noch nicht getestet, siehe den nächsten Abschnitt.

## 25.12.2026 · Schnellstart in der App und fertiger Schreibtisch

- **vphone (iOS 27.0.1), IPA ohne JIT aus Lauf 51682027616 (Commit 2c9ee4a), Image `-3`: Der Zustand vom x86-PC lädt in der App.** Das Anmeldebild stand auf dem ersten Foto nach 30 s. Der Kaltstart hatte dort 2 h 33 min gebraucht.
- Der erste Durchgang war ungültig: Auf dem Telefon lag noch eine alte Testsitzung, die App hat sie wie vorgesehen behalten. `scripts/vphone_test.py` legt eine alte Testsitzung jetzt zur Seite und gibt die Größe des ausgepackten Zustands aus.
- **FAIL:** Das Anmeldebild blieb auf dem vphone unverändert (auch die Uhr) und wurde nach rund 20 Minuten schwarz, getippter Text erschien nicht. Das Telefon rechnet dort um ein Vielfaches langsamer als der PC. Grund war ein Neustart des Gasts, siehe den nächsten Abschnitt.
- Die Uhr im Gast stimmt nach dem Laden, am PC knapp drei Stunden nach dem Sichern geprüft, ohne Zutun (`date` gegen die PC-Uhr).
- **Reaktionszeit am PC (QEMU 10.0.12-utm):** Im Anmeldefenster 1,0 bis 4,6 s je Zeichen, im Terminal meist 0,1 bis 1,4 s (einmal 3,8 s), vom Passwort bis zum Schreibtisch 86 s. Grund laut Quelltext: `loginwindow` zeichnet bei jedem Zeichen das ganze Bild neu.
- **Konsequenz:** Image `-4` enthält den Zustand mit fertigem Schreibtisch. Das Konto „user“ meldet sich ohne Passwort selbst an, über PureDarwins eigenes `autoLoginUser` und die Marke `/var/db/.AppleSetupDone`. Das Konto darf ohnehin alles per `sudo` ohne Passwort, den Zugang schützt die Sperre des iPhones.
- **Am PC geprüft:** Schreibtisch mit Terminal nach 7,6 bis 10,3 s, `scripts/desktop_test.py --state --auto` alles PASS (Editor mit Umlauten, Fenster ziehen, Ausschalten, Kaltstart mit 150,6 s bis zum Schreibtisch, Datei nach Neustart). Zustand 771 MB, gepackt 96 MB, Image 612 MB.
- Simulator, Lauf 51689679519 (Commit 2c9ee4a, mit JIT): Tippen, Einfügen, Fortsetzen und alle Unit-Tests PASS, auch die neuen zum Schnellstart. **Monitor FAIL, 4 von 5 Wechseln:** Im ersten blieb der Monitor 45 s schwarz und der Gast auf dem iPhone. `scripts/test-ios.sh` steckt einen ganz schwarzen Monitor jetzt höchstens zweimal neu an und sichert dabei das Systemprotokoll. Lauf 51679964874 davor lief in die Zeitgrenze von 60 Minuten, Abfragen der Oberfläche hingen dort über 30 s.

## 25.12.2026 · Kernel-Abstürze bei knapper Rechenzeit

- **Befund:** Der Gast auf dem vphone hatte neu gestartet, sein Kernelprotokoll begann von vorn. Im Simulator-Lauf 51701783479 (Commit d2d3023, mit JIT) startete der Gast ebenfalls neu, deshalb fielen dort Tippen, Einfügen, Fortsetzen und alle fünf Monitorwechsel durch.
- **Am PC nachgestellt:** Kaltstart mit 4 Gast-Kernen auf ein bis zwei ausgelasteten PC-Kernen, 3 von 3 Versuchen enden in `Spinlock … timeout` oder `Mutex interlock … timeout`. Mit wechselnder Last (60 s knapp, 45 s frei) 2 von 2.
- **Ursache:** `lock_panic_timeout` in XNU ist als Zahl von Takten festgelegt (0xc00000), gedacht als 524 ms bei 24 MHz. Der Zähler läuft in QEMU mit 1 GHz, daraus werden 13 ms. `slto_us` und `tlto_us` ändern diesen Wert nicht. Hält der PC oder das iPhone einen Gast-Kern so lange an, während er eine Sperre hat, stürzt der Kernel ab.
- **Lösung:** PureDarwin hat dafür das Boot-Argument `no_lock_timeouts=1`. Damit 3 × 25 Minuten bei dauernd knapper Rechenzeit ohne Absturz, und 3 von 3 Versuchen mit wechselnder Last erreichen den Schreibtisch ohne Neustart.
- **Bleibt:** Eine Anfrage zwischen zwei Gast-Kernen bricht weiter nach 6 s ab (`XCALL_ACK_TIMEOUT_NS`), dafür gibt es kein Boot-Argument. In den Versuchen trat das nicht auf. Eine echte Verklemmung im Kernel würde jetzt hängen statt neu zu starten.
- **Image `-5`** ist Image `-4` mit diesem Boot-Argument und neuem Zustand. Am PC `scripts/desktop_test.py --state --auto` alles PASS: Schreibtisch nach 10,3 s, Editor mit Umlauten, Fenster ziehen, zweimal Ausschalten, Kaltstart 189,6 s (auf dem PC liefen dabei weitere Gäste), Datei nach Neustart. Image `-4` ist entfallen. Das Konsolen-Image `-2` für den Simulator-Test hat das Argument ebenfalls.
- Das Mitschreiben der seriellen Konsole (`vphone_test.py --serial`, zeitweise auch `test-ios.sh`) blieb leer, weil der Gast dieser Images dort nichts ausgibt. Einen Neustart des Gasts erkennt `test-ios.sh` deshalb weiter am Bild: Nach dem Fortsetzen muss die alte Ausgabe noch dastehen.
- **vphone mit Commit 0b1f3da (Lauf 51717931020, ohne JIT) und Image `-5`:** Die Startansicht besteht. Der fertige Schreibtisch mit Terminal steht im ersten Bild nach 30 s und lief 45 Minuten ohne Neustart weiter (Uhr im Gast geht mit). Echte Tastencodes (`input.hid`, Seite 7) kommen an: Auf das getippte `id` antwortet das Terminal mit `uid=501(user) gid=20(staff) …`. Wegen der doppelten Emulation dauerte das rund 15 Minuten. Text über `input.type` kam nicht an. Das ist kein Maß für die Geschwindigkeit auf einem echten iPhone.
- **Simulator-Läufe 51715968745 und 51732194447:** ohne Ergebnis, der Simulator hing beim Start der App bis zum Zeitlimit. `test-ios.sh` bricht das jetzt nach 12 Minuten ab und wiederholt genau einmal, im Protokoll sichtbar.
- **Simulator-Lauf 51744185167 (Commit c47c30f, mit JIT, App-Code wie 0b1f3da):** Oberfläche, Einzeltests, Tippen, Fortsetzen und fünf von fünf Monitorwechseln PASS, kein Neustart. Beim ersten Wechsel blieb der Monitor schwarz und kam nach erneutem Anstecken nach 6 s. Der Lauf steht auf failure, weil die Texterkennung in `|sh` ein Leerzeichen las. Im Bild steht der eingefügte Kopplungsbefehl Zeichen für Zeichen richtig, die Prüfung lässt das Leerzeichen jetzt zu.
- **JIT-App aus Lauf 51735068608 (Commit 42a7b96):** auf dem vphone Startansicht, 30 s und Home-Gegenprobe PASS.
- **JIT-App startete auf dem vphone nicht** (Lauf 51715965185, zweimal, auch auf frisch gestartetem Telefon): `Launchd job spawn failed`, POSIX-Fehler 85. UTMs `package.sh` gibt der JIT-App Rechte wie `dynamic-codesigning` und `com.apple.private.hypervisor` mit. Dieselbe IPA, nur mit `get-task-allow` und den beiden Speicherrechten neu signiert, besteht Startansicht, 30 s und Home-Gegenprobe. `build-ios.sh` lässt die Rechte jetzt weg, `check_ipa.py` weist IPAs damit zurück. Ob iloader sie beim Signieren selbst entfernt hätte, ist nicht getestet. Ein Gaststart mit JIT ist auf dem vphone nicht geprüft.
