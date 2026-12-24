# VibeDesk

Ein eigener Desktop als normale iPhone-App. Mit einem Monitor an USB-C zeigt der Monitor Fenster, Browser, Editor und Dateien, das iPhone ist Trackpad und Tastatur. Ohne Monitor läuft derselbe Desktop auf dem iPhone. Alles läuft direkt auf dem iPhone, ohne Emulation, JIT, Server oder zweiten Rechner.

Kein macOS und kein Nachbau davon. Andere iPhone-Apps kann iOS in den Fenstern nicht zeigen.

## Bedienung

| Zweck | iPhone als Trackpad | Tastatur und Maus |
|---|---|---|
| Klicken, Rechtsklick | tippen, mit zwei Fingern tippen | linke, rechte Taste |
| Ziehen | gedrückt halten oder doppelt tippen und ziehen | Taste halten |
| Scrollen | zwei Finger | Mausrad |
| Fenster anordnen | an den Rand ziehen | ⌃⌥ und Pfeile |
| Fenster wechseln, Vollbild | Menü „Fenster“ | ⌥Tab, ⌃⌘F |
| Alles suchen, rechnen | Lupe im Dock | ⌃Leertaste oder ⌥Leertaste |
| Vier Schreibtische | Menü „Schreibtisch“ | ⌃← ⌃→, mit ⇧ kommt das Fenster mit |
| Alle Fenster zeigen | Menü „VibeDesk“ | ⌃↑ oder F3 |

- **Text:** Kopieren gilt für das ganze iPhone, in beide Richtungen.
- **Dateien:** „Vom iPhone holen“ und „An iPhone-App senden“ in „Dateien“. Aus anderen Apps über „Teilen“, VibeDesk. Der Ordner „Dokumente“ erscheint auch in der iPhone-App „Dateien“. Ordner aus iCloud Drive oder von einem USB-Stick lassen sich einbinden.
- **Dateien ziehen:** in Ordner, in den Papierkorb und auf Webseiten zum Hochladen (bis 60 MB). ZIP packen und entpacken über den Rechtsklick, ⌘F sucht im Ordner.
- **Zuletzt Kopiertes:** ⇧⌘V zeigt die letzten 15 Texte, die im Desktop kopiert wurden. Sie bleiben nur im Arbeitsspeicher.
- **Webseite als App:** Browser-Menü, „Als App ins Dock“.
- **Werbung:** Eine kleine eingebaute Liste sperrt bekannte Werbedienste, abschaltbar in den Einstellungen.
- **Passwörter, Passkeys, Datumsfelder:** „Auf dem iPhone bedienen“ holt die Webseite zum direkten Berühren aufs iPhone.
- **Maus ohne Wirkung:** AssistiveTouch in den Bedienungshilfen einschalten.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `Core/` | Fensterlage, Textbearbeitung, Adressen, Dateinamen, Rechnen, ZIP-Verzeichnis. Ohne UIKit, Tests laufen unter Linux |
| `Web/bridge.js` | Stellt Zeiger und Tasten in Webseiten nach. Läuft in einer eigenen JavaScript-Welt, die Seite sieht sie nicht |
| `Web/page.js` | Vollbild einer Webseite füllt das Fenster |
| `App/Desk.swift` | Monitor, iPhone, Eingaben, Austausch |
| `App/DesktopView.swift`, `WindowView.swift` | Desktop, Dock, Menüs, Zeiger, Fenster |
| `App/WebSurface.swift`, `Browser.swift` | Webseiten bedienen, Tabs, Downloads |
| `App/Launcher.swift`, `SmallApps.swift` | Suche, Fensterübersicht, Notizen, Rechner, ZIP |
| `App/Phone.swift`, `KeySink.swift`, `MouseInput.swift` | Trackpad, Tastatur, Maus |
| `App/SelfTest.swift` | Bedient den Desktop im Simulator, nur in Debug-Builds |

**Warum so:** iOS nimmt auf dem Monitor keine Eingaben an und gibt dort keinen Tastaturfokus. Darum gibt es genau einen Weg für Eingaben: Maus, Trackpad und Berührung werden zu `PointerEvent`, Tasten zu `KeyStroke`, und der Desktop verteilt sie. Schreibmarke und Markierung zeichnet die App selbst.

**Neues Programm:** eine Unterklasse von `DeskContent` und ein Eintrag in `DeskApp`. So lässt sich später auch PureDarwin als Fenster einbinden.

Installieren und auf dem iPhone prüfen: [GERAETETEST.md](GERAETETEST.md)

## Bauen und testen

| Zweck | Befehl |
|---|---|
| Rechenkern | `swift test --package-path desk/Core`, ohne Swift: `docker run --rm -v "$PWD/desk/Core:/s" -w /s swift:6.2-noble swift test` |
| Bedienung von Webseiten | `node desk/WebTests/test.js` (braucht Playwright), `BROWSER=webkit` nimmt WebKit |
| Web-Editoren (Quill, CodeMirror, ProseMirror, Lexical, Monaco) | in `desk/WebTests/editors`: `npm install --ignore-scripts && npm run build && npm test` |
| IPA und Simulator | GitHub Actions „VibeDesk bauen und testen“, startet beim Hochladen von selbst |

## Grenzen

- Wechselt man auf dem iPhone die App, kann der Monitor zum gespiegelten iPhone zurückfallen (Angabe aus einem ähnlichen Projekt). Im Simulator mit iOS 27.2 blieb der Desktop stehen, auf einem echten iPhone ist es nicht geprüft.
- Inhalte fremder Stylesheets sind für die Seite gesperrt, dort fehlen Effekte beim Überfahren mit dem Zeiger.
- ZIP: keine verschlüsselten Archive.
- Mit kostenloser Apple-ID muss die App alle 7 Tage erneuert werden.
