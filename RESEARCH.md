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
