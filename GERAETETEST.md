# Test auf dem echten iPhone

Bisher wurde nichts davon auf einem echten iPhone geprüft. Installation und erste Sitzung stehen in [README.md](README.md). Bitte die Reihenfolge einhalten und bei jedem Punkt „ja“, „nein“ oder die Zeit notieren. Bei „nein“ hilft ein Foto.

Vorher notieren: iOS-Version, kostenloses oder bezahltes Entwicklerkonto, freier Speicher, `project_sha` aus der `build.json` der IPA.

## 1. Start (zuerst, davon hängt alles ab)

| Schritt | Erwartet |
|---|---|
| App öffnen | Deutsche Startansicht, kein Absturz |
| Image einrichten | Prüfung läuft durch, danach „Eingerichtet und startbereit“ |
| „Starten“ tippen, Uhr starten | Schnellstart: Das Anmeldebild kommt ohne langes Hochfahren, nach dem Passwort der Desktop. Zeit bis zu beidem notieren. Meldet die App, dass der Schnellstart nicht geklappt hat, das notieren und noch einmal „Starten“ tippen |
| Im Gast ausschalten, noch zweimal starten | Diesmal fährt PureDarwin ganz hoch, mehrere Minuten schwarz, dann beide Male wieder der Desktop. Zeiten notieren |

Schließt sich die App beim Start von selbst, reicht wahrscheinlich der Speicher nicht, den iOS einer App gibt. Dann bitte hier aufhören und Bescheid geben. Nach 30 Minuten ohne Bild ebenfalls abbrechen.

## 2. Datei und Eingabe

| Schritt | Erwartet |
|---|---|
| Im Editor eine Datei mit `äöüß @` anlegen und speichern | Zeichen stimmen |
| Datei im Terminal mit `cat` lesen | Gleicher Inhalt |
| Kopieren, Einfügen, Rechtsklick, Fenster ziehen, Scrollen | Geht mit Touch, dann mit externer Tastatur und Maus |
| Im Gast ausschalten, neu starten, Datei öffnen | Inhalt unverändert, Weiterschreiben geht |

## 3. Pause

| Schritt | Erwartet |
|---|---|
| Zum Home-Bildschirm, 30 Sekunden warten, zurück | Sitzung unverändert |
| iPhone sperren und entsperren | Sitzung unverändert |
| 30 Sekunden auf dem Home-Bildschirm warten, App ganz schließen, öffnen, „Fortsetzen“ | Offene Fenster sind noch da, die Uhr stimmt nach wenigen Sekunden |

## 4. Monitor an USB-C

| Schritt | Erwartet |
|---|---|
| Monitor im Betrieb anstecken | Monitor zeigt den Gast, iPhone zeigt Trackpad und Werkzeugleiste |
| Fünfmal ab- und wieder anstecken | Jedes Mal Bild auf dem Monitor, nach dem Abstecken läuft dieselbe Sitzung auf dem iPhone weiter |
| App mit angestecktem Monitor starten | Gast erscheint auf dem Monitor |

## 5. Dauer und Unabhängigkeit

| Schritt | Erwartet |
|---|---|
| 30 Minuten Dateimanager, Editor und Terminal | Kein Absturz. Wärme und Reaktionszeit beim Tippen notieren |
| Flugmodus an, WLAN aus, App ganz schließen und neu starten | App und Desktop starten ohne Netz und ohne PC |

## 6. Dateien und Text austauschen

Kopplung wie in der [README.md](README.md) beschrieben, nur einmal nötig.

| Schritt | Erwartet |
|---|---|
| Kopplungsbefehl kopieren, im Terminal einfügen, bestätigen | „Fertig“, danach kennt ein neues Terminal den Befehl `iphone` |
| Foto in der Dateien-App in den Ordner „Austausch“ der App legen, im Terminal `iphone holen` mit dem Dateinamen | Datei liegt im Gast und lässt sich öffnen |
| Im Gast `iphone senden` mit einem Dateinamen | Datei liegt in der Dateien-App unter „Austausch“ |
| Im Gast `iphone text Grüße`, dann in einer anderen iPhone-App einfügen | „Grüße“ erscheint |

## Rückweg

Die App löschen entfernt Image, Sitzung und Dateien. Danach kann das Profil weg, und der Entwicklermodus lässt sich wieder ausschalten.
