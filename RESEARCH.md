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
- **Monitor an- und abstecken: FAIL, 2 von 5 Wechseln** (Lauf 51502680879, Commit d52a020). `simctl io screenConfig --display=external` schaltet den zweiten Bildschirm. In den Wechseln 2, 4 und 5 fand die Texterkennung den Gast nicht auf dem Monitor; das angesehene Bild aus Wechsel 2 war schwarz. Nach jedem Abstecken stand dieselbe Sitzung auf dem iPhone. Vermutete Ursache aus dem Quelltext: Das alte Monitorfenster meldet sich erst ab, wenn das neue schon angemeldet ist. Korrektur in Commit 3ddeeec, **noch nicht getestet**.
- Der Desktop wurde noch nicht in der App getestet: Es gibt kein offizielles ARM64-Desktop-Image, und eigene VM-Images kommen nicht auf den Runner.

## 24.12.2026 · vphone

- Sieben Versuche, das Telefon anzulegen: sechs brachen beim Aufspielen mit „Could not read data (-256)“ ab. In den Fehlversuchen lief daneben eine zweite WSL-Umgebung, deren Ende mit den Abbrüchen zusammenfiel. Ohne sie kam der siebte Versuch erstmals über diese Stelle hinaus.
- Upstream: vphone nutzt Apples iOS-Firmware in QEMU. Das widerspricht nach Angabe des Projekts Apples iOS-Lizenz. Firmware und Telefonordner bleiben außerhalb des Repositories.
- App auf dem Telefon (iOS 27.0.1, IPA aus Lauf 51485428771): Installation 39 s, Startansicht nach 14 s, nach 30 s noch im Vordergrund, Gegenprobe Home-Bildschirm: PASS. Vorher muss die erste Einrichtung des Telefons durch sein (rund 6 Minuten), und die automatische Sperre muss aus sein.
- Desktop in der App auf dem Telefon (IPA aus Lauf 51501365814, ohne JIT): Die App lief 32 Minuten mit rund 330 % CPU, das Bild blieb schwarz. **Desktop damit nicht nachgewiesen.** Das Skript meldete dafür PASS; ein durchgehend schwarzes Bild zählt jetzt als BLOCKED. Die Sitzungsdatei aus dem laufenden Telefon belegt aber, dass PureDarwin startet: `/var/run/utmpx` rund 6 Minuten nach dem Start, danach laufend neue Dienstprotokolle, letzter Schreibzugriff nach 33 Minuten. Das Telefon ist selbst emuliert, die Zeiten sagen nichts über ein echtes iPhone.
- **Anmeldebild des Desktops in der App auf dem Telefon erschienen** (gleiche Sitzung, iOS 27.0.1, ohne JIT, am Foto abgelesen): rund 2 Stunden 33 Minuten nach dem Start, Deutsch, volle Breite, unverzerrt. Auf dem PC braucht dasselbe Image 65 s. Die reine Wartezeit kommt aus der doppelten Emulation.
- Eingabe auf dem Telefon: gegen 07:27 Tastencodes gesendet, um 08:00 stand das erste Zeichen im Passwortfeld (am Foto abgelesen). Tasten kommen also im Desktop an. Die Anmeldung selbst ist dort noch nicht erreicht. Für Bedienung und Geschwindigkeit taugt das doppelt emulierte Telefon nicht, das bleibt dem echten iPhone vorbehalten.

## 24.12.2026 · Zweiter Weg: nativer Desktop (VibeDesk)

- Anlass: Das iPhone soll für Menschen ohne PC der einzige Rechner sein. Emulation ist dafür zu langsam (siehe Leistung). VibeDesk läuft als normale App ohne Emulation, PureDarwin wird parallel weiterentwickelt. Aufbau: [desk/README.md](desk/README.md).
- Upstream, Apple: Auf dem iPhone bekommt eine App den Monitor nur zum Anzeigen (`windowExternalDisplayNonInteractive`). Mit dem SDK von iOS 27 muss sie ihn über `registerSceneAccessory` anmelden, sonst spiegelt iOS nur ([Apple](https://developer.apple.com/documentation/uikit/presenting-content-on-a-connected-display.md)).
- Upstream, Erfahrungen anderer: `GCMouse` liefert Mausbewegungen auch auf dem iPhone, den Systemzeiger kann man dort nicht ausblenden ([Forum](https://developer.apple.com/forums/thread/677631)). Ohne `UIApplicationSupportsIndirectInputEvents` kommt nichts an ([muguet](https://github.com/c22dev/muguet/pull/10), auf einem iPad getestet).
- Vergleich: [XeOS](https://apps.apple.com/us/app/xeos-external-display-desktop/id6758286241) (App Store, Käufe in der App) und [DeskMode](https://github.com/micull199/desktop-productivity-app) (Quelltext ohne erkennbare Lizenz, deshalb nichts übernommen) lösen es ebenso: eigener Zeiger, nachgestellte Ereignisse in Webseiten. Beide nennen fremde eingebettete Rahmen als Lücke. VibeDesk erreicht sie über eine Zufallszahl, mit der sich jeder Rahmen selbst bei der App meldet.
- Eigener Test, Linux: Rechenkern 13 von 13, Browser-Brücke in Chromium 22 von 22. Das sagt noch nichts über WebKit auf dem iPhone.
- GitHub: Der Standard-Runner `xcode-27` ist für öffentliche Repositories laut [GitHub](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) kostenlos. Mac-Läufe brechen zurzeit öfter nach 15 Minuten ohne Rechner ab, auch [bei anderen](https://github.com/orgs/community/discussions/215089). Dann hilft nur neu starten.

### Erster Simulatorlauf von VibeDesk

- Lauf [51555217078](https://github.com/tckwonka/Vibe-IOSX/actions/runs/51555217078), Commit 83e6e62, Xcode 27.1, Simulator iPhone Duo mit iOS 27.2. Kein echtes iPhone.
- IPA gebaut und geprüft: 787 KB, ARM64, Geräteplattform, unsigniert.
- Bedientests ohne Monitor: 16 von 20 bestanden. Fehler: Mausrad scrollte doppelt, Download kam nicht an, Sitzung kam danach nicht zurück, dazu ein Testfehler bei der Fensterbreite.
- Monitor: War er beim Start schon angesteckt, blieb er schwarz. Danach fünf von fünf Wechseln ohne Fensterverlust.
- App-Wechsel: Der Monitor zeigte weiter den Desktop, nachdem der Test die Einstellungen geöffnet hatte. Ein Bild des iPhones fehlt dazu, und auf einem Gerät kann es anders sein.
- Tempo bis zur Antwort der Webseite: Zeiger Median 1,1 ms, 95 % unter 3,8 ms. Taste Median 7,8 ms, 95 % unter 15,4 ms.
- Konsequenz: Fehler behoben, Nachtest offen. Tests laufen ab jetzt auf einem iPhone 18 Pro.
- Web-Editoren lokal in WebKit (Playwright 1.63): 45 von 45 Schritten in Quill, CodeMirror, ProseMirror, Lexical und Monaco bestanden. Google Docs und Office sind damit nicht geprüft.

### Zweiter und dritter Simulatorlauf von VibeDesk

- Lauf [51575796291](https://github.com/tckwonka/Vibe-IOSX/actions/runs/51575796291), Commit 0d51be4, iPhone 18 Pro mit iOS 27.2. Kein echtes iPhone.
- Bedientests am Monitor: 30 von 30. Ohne Monitor: 28 von 30. Beim Ziehen lag das Ziel außerhalb des schmalen Fensters, eine Seite vom Testserver lud zu langsam. Berührung und Bildschirmtastatur: bestanden. iOS 26.5 ohne Monitor: 28 von 31.
- Start mit angestecktem Monitor: bestanden, seit die Anmeldung erst nach dem Anzeigen der Ansicht läuft.
- Wechsel: 3 von 5. In den beiden anderen meldete der Simulator der App nur einen Bildschirm. Der Test wartet jetzt bis zu 30 s und trennt diesen Fall als BLOCKED ab.
- App-Wechsel, an den Bildern: Auf dem iPhone liegen die Einstellungen vorn, der Monitor zeigt weiter den Desktop, vermutlich als stehendes Bild. Auf einem Gerät ungeprüft.
- Tempo am Monitor: Zeiger Median 1,5 ms, Taste Median 5,0 ms, 95 % unter 7,6 ms.
- Echte Seiten: YouTube, Office-Startseite, GitHub, OpenStreetMap, Excalidraw und Tagesschau laden in voller Breite. Wikipedia war vergrößert, die Tagesschau zeigte ein App-Store-Banner. Beides ist geändert, Nachtest offen. Google Tabellen und alles hinter einer Anmeldung sind nicht geprüft.

### Vierter und fünfter Simulatorlauf von VibeDesk

- Lauf [51579449007](https://github.com/tckwonka/Vibe-IOSX/actions/runs/51579449007), Commit 4aa79d1, iPhone 18 Pro mit iOS 27.2. Kein echtes iPhone. Bedientests je 29 von 30, mit und ohne Monitor. Start mit angestecktem Monitor bestanden, Wechsel 5 von 5 nach 17, 13, 7, 3 und 3 s.
- Bilder dieses Laufs angesehen: Wikipedia in normaler Größe, Banner der Tagesschau weg, Google Tabellen leitet auf die Anmeldeseite um. Hinter der Anmeldung ist nichts geprüft.
- Lauf [51583890941](https://github.com/tckwonka/Vibe-IOSX/actions/runs/51583890941) sollte klären, ob die Oberfläche stehen bleibt. iOS 27.2: kein Stillstand gemeldet, ein Bedientest wegen Zeitablauf beim Laden der Testseite FAIL. Start mit Monitor FAIL und Wechsel 1 BLOCKED, weil der Simulator der App keinen Monitor meldete. Wechsel 2 bis 5 bestanden.
- iOS 26.5: beim Start 8,3 s und 4,4 s Stillstand. Der Stapel zeigt `UIPasteControl` beim ersten Layout in einer synchronen Systemanfrage. Das Mausrad scrollte innere Bereiche doppelt so weit.
- Konsequenz: Der Einfügen-Knopf entsteht erst nach dem ersten Bild, das Mausrad setzt feste Ziele (Commit 67f6836). Nachtest offen.

### Sechster Simulatorlauf von VibeDesk: ohne Fehler

- Lauf [51588525983](https://github.com/tckwonka/Vibe-IOSX/actions/runs/51588525983), Commit 67f6836, zweiter Anlauf (der erste bekam keinen Mac). Simulator, kein echtes iPhone.
- iPhone 18 Pro mit iOS 27.2: Bedientests 30 von 30 ohne Monitor und 30 von 30 mit Monitor, Berührung und Bildschirmtastatur bestanden, acht echte Seiten in 1920 Breite geladen.
- Start mit angestecktem Monitor bestanden. Wechsel 5 von 5 nach 3, 4, 3, 153 und 3 s. Die 153 s kamen vom Runner: Die Warteschleife in `desk/test.sh` liest nur eine Protokolldatei und macht höchstens 15 Pausen zu 2 s, sie wäre sonst nach rund 30 s fertig gewesen. Der ganze Mac stand also zeitweise. Dazu passt die Pause von 142 s in einem anderen Test desselben Laufs. Wie schnell die App in diesem Wechsel war, ist damit nicht gemessen. Auf dem Gerät nachmessen.
- iPhone 17 Pro Max mit iOS 26.5: 30 von 30, kein Stillstand mehr beim Start, Mausrad richtig. Monitor dort nicht geprüft (braucht Xcode 27).
- Tempo am Monitor: Zeiger Median 1,1 ms, Taste Median 5,8 ms, 95 % unter 10,5 ms.
- IPA aus dem Job `xcode-27`: SHA-256 `3643fc3aba5c108066590c4b749b166bf444b860c7b3a257f7119f77616260d2`.
- Offen: Start auf dem vphone, echtes iPhone, Google Docs und Office mit Anmeldung.
