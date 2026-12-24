# VibeDesk auf dem echten iPhone testen

Bisher lief VibeDesk nur im Simulator. Jede Zeile nennt, was passieren soll. Bitte aufschreiben, was abweicht.

## Installieren

1. Windows-PC mit iTunes und USB-Kabel: [iloader](https://github.com/nab138/iloader) öffnen und SideStore installieren. Die Apple-ID gibst du nur dort ein.
2. Auf dem iPhone unter „VPN und Geräteverwaltung“ dem Profil vertrauen, unter „Datenschutz und Sicherheit“ den Entwicklermodus einschalten.
3. LocalDevVPN einschalten, `VibeDesk.ipa` in SideStore öffnen und installieren.

Mit kostenloser Apple-ID alle 7 Tage in SideStore erneuern. JIT ist nicht nötig. Rückweg: App löschen. Damit sind auch ihre Dateien weg, vorher in „Dateien“ sichern.

## Prüfliste

| Nr. | Test | Erwartet |
|---|---|---|
| 1 | App ohne Monitor öffnen | Desktop mit Dock in wenigen Sekunden |
| 2 | „Texte“ öffnen, `äöüß @€` tippen, ⌘S, App ganz schließen und neu öffnen | Datei und Fenster sind wieder da |
| 3 | Monitor an USB-C anstecken, App offen | Monitor zeigt den Desktop, iPhone wird Trackpad |
| 4 | Monitor schon vor dem Start angesteckt | wie 3 |
| 5 | Fünfmal ab- und anstecken | jedes Mal dieselben Fenster |
| 6 | Mit Monitor auf dem iPhone eine andere App öffnen | Offen: bleibt der Desktop stehen, oder spiegelt der Monitor das iPhone? Danach zurück in VibeDesk: Fenster unverändert |
| 7 | Tastatur anschließen: tippen, ⌃Leertaste, ⌥Tab, ⌃← ⌃→ | Text, Suche, Fensterwechsel, Schreibtischwechsel |
| 8 | Maus anschließen: klicken, Rechtsklick, ziehen, Rad | Zeiger auf dem Monitor folgt. Sonst AssistiveTouch einschalten und noch einmal |
| 9 | In einer iPhone-App Text kopieren, im Desktop ⌘V, dann umgekehrt | Text kommt an, iOS fragt beim ersten Mal nach Erlaubnis |
| 10 | Datei aus der App „Dateien“ über „Teilen“ an VibeDesk schicken | Datei öffnet sich im Desktop |
| 11 | Google Docs oder Office im Browser anmelden und schreiben | Tippen, Markieren, Kopieren. Klemmt die Anmeldung: Menü „Tab“, „Auf dem iPhone bedienen“ |
| 12 | Video abspielen, Vollbild, iPhone sperren | Vollbild füllt den Monitor, Ton läuft weiter |
| 13 | 30 Minuten Browser, Dateien und Editor | keine Abstürze, iPhone höchstens handwarm, Akku notieren |
| 14 | Flugmodus, App neu starten | alles außer Webseiten geht |
