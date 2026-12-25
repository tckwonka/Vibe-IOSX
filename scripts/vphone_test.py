#!/usr/bin/env python3
"""Prueft eine IPA auf einem laufenden vphone-Telefon: installieren, starten, Startansicht erkennen, nach 30 s
noch im Vordergrund. Mit --guest wird zusaetzlich das Gast-Image eingerichtet und PureDarwin gestartet.
Jeder Schritt endet als PASS, FAIL, BLOCKED oder SKIPPED mit Grund und Dauer. Exit 0 nur, wenn alles PASS ist."""
import argparse, base64, hashlib, importlib.util, json, plistlib, sys, time
from pathlib import Path


class Blocked(Exception):
    pass


class Run:
    def __init__(self, a):
        self.a, self.steps, self.out = a, [], Path(a.out)
        self.out.mkdir(parents=True, exist_ok=True)
        spec = importlib.util.spec_from_file_location("vphoned", Path(a.app_dir) / "vphoned.py")
        self.v = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.v)
        self.v.PORT = a.port

    def step(self, name, fn, needs_ok=True):
        start = time.time()
        if needs_ok and any(s["result"] != "PASS" for s in self.steps):
            result, reason = "SKIPPED", "ein frueherer Schritt ist nicht bestanden"
        else:
            try:
                result, reason = "PASS", fn() or ""
            except Blocked as e:
                result, reason = "BLOCKED", str(e)
            except Exception as e:  # jeder andere Fehler ist ein FAIL, nie ein stiller Erfolg
                result, reason = "FAIL", f"{type(e).__name__}: {e}"
        self.steps.append({"step": name, "result": result, "reason": str(reason)[:500], "seconds": round(time.time() - start, 1)})
        print(f"{result:8}{name}: {str(reason)[:200]} ({self.steps[-1]['seconds']} s)", flush=True)

    # --- Telefon ---
    def shot(self, name):
        (self.out / f"{name}.jpg").write_bytes(base64.b64decode(self.v.rpc("screen.screenshot")["data"]))

    def ids(self):
        """Kennungen und Texte der sichtbaren Oberflaeche."""
        found, todo = set(), [self.v.rpc("ui.tree", {"nested": True}).get("roots", [])]
        while todo:
            n = todo.pop()
            if isinstance(n, list):
                todo += n
            elif isinstance(n, dict):
                found |= {n.get("identifier"), n.get("label")}
                todo.append(n.get("children") or [])
        return found - {None, ""}

    def foreground(self):
        return self.a.bundle_id in json.dumps(self.v.rpc("apps.foreground"))

    def start_view(self):
        return self.foreground() and self.a.start_id in self.ids()

    def wait(self, what, fn, seconds):
        end = time.time() + seconds
        while time.time() < end:
            try:
                if fn():
                    return
            except RuntimeError:
                pass  # Oberflaeche wechselt gerade
            time.sleep(2)
        raise AssertionError(f"{what} nach {seconds} s nicht erreicht")

    def tap(self, identifier):
        self.v.rpc("ui.tap_element", {"identifier": identifier, "match": "exact"})

    # --- Schritte ---
    def checksum(self):
        have = hashlib.sha256(Path(self.a.ipa).read_bytes()).hexdigest()
        assert have == self.a.sha256.lower(), f"IPA hat {have[:16]}, erwartet {self.a.sha256[:16]}"
        return have[:16]

    def reachable(self):
        try:
            self.v.http("GET", "/v1/health", timeout=10)
            for left in range(8, -1, -1):  # kurz nach dem Hochfahren laesst sich der Sperrbildschirm noch nicht oeffnen
                try:
                    self.v.rpc("screen.unlock")
                    return
                except RuntimeError:
                    if not left:
                        raise
                    time.sleep(10)
        except (OSError, RuntimeError) as e:
            raise Blocked(f"Telefon auf Port {self.a.port} nicht erreichbar: {e}")

    def install(self):
        try:
            self.v.rpc("apps.terminate", {"bundle_id": self.a.bundle_id})
            time.sleep(3)
        except RuntimeError:
            pass  # App ist noch nicht installiert oder laeuft nicht
        guest = "/var/root/Library/Caches/" + Path(self.a.ipa).name
        self.v.put(self.a.ipa, guest)
        self.v.rpc("apps.install", {"path": guest}, timeout=600)

    def launch(self):
        self.v.rpc("apps.terminate", {"bundle_id": self.a.bundle_id}) if self.foreground() else None
        self.v.rpc("screen.unlock")
        time.sleep(2)
        self.v.rpc("apps.launch", {"bundle_id": self.a.bundle_id})
        self.wait("Startansicht", self.start_view, 90)
        self.shot("startansicht")

    def stays(self):
        time.sleep(30)
        self.shot("nach-30s")
        assert self.start_view(), "Startansicht nicht mehr im Vordergrund"

    def home_is_rejected(self):
        self.v.rpc("input.button", {"name": "home"})
        time.sleep(4)
        self.shot("home")
        assert not self.start_view(), "Pruefung haelt den Home-Bildschirm fuer die App"

    def guest(self):
        data = self.v.rpc("apps.data_dir", {"bundle_id": self.a.bundle_id})
        path = data if isinstance(data, str) else next(x for x in data.values() if isinstance(x, str) and x.startswith("/"))
        self.v.rpc("apps.terminate", {"bundle_id": self.a.bundle_id})
        # Eine fruehere Testsitzung wird zur Seite gelegt, sonst startet sie statt des uebergebenen Images. Geloescht wird nichts.
        have = {e["name"] for e in self.v.rpc("files.list", {"path": f"{path}/Documents"})["entries"]}
        if "PureDarwin.utm" in have:
            self.v.rpc("files.rename", {"from": f"{path}/Documents/PureDarwin.utm", "to": f"{path}/Library/PureDarwin-{int(time.time())}.utm"})
            print("Fruehere Testsitzung nach Library verschoben")
        self.v.put(self.a.guest, f"{path}/Documents/{Path(self.a.guest).name}")
        self.v.rpc("apps.launch", {"bundle_id": self.a.bundle_id})
        self.wait("gefundenes Image", lambda: self.ids() & {"pd.setup", "pd.start"}, 90)
        if "pd.setup" in self.ids():
            self.tap("pd.setup")
        self.wait("Startknopf", lambda: "pd.start" in self.ids(), 900)
        self.shot("eingerichtet")
        size = {e["name"]: e["size"] for e in self.v.rpc("files.list", {"path": f"{path}/Documents/PureDarwin.utm/Data"})["entries"]}
        assert size["puredarwin-base.qcow2"] > 0.8 * Path(self.a.guest).stat().st_size, "Eingerichtet ist ein anderes Image"
        print(f"Schnellstart: UEFI-Variablen mit Zustand {size['efi_vars.fd'] / 1e6:.0f} MB")
        if self.a.serial:
            # Nur zur Fehlersuche: die serielle Konsole des Gasts landet als Datei im App-Ordner und danach im Ergebnis
            self.v.rpc("apps.terminate", {"bundle_id": self.a.bundle_id}); time.sleep(3)
            local, remote = self.out / "config.plist", f"{path}/Documents/PureDarwin.utm/config.plist"
            self.v.get(remote, str(local)); cfg = plistlib.loads(local.read_bytes())
            cfg["QEMU"]["AdditionalArguments"] = ["-serial", f"file:{path}/Documents/konsole.log"]
            local.write_bytes(plistlib.dumps(cfg)); self.v.put(str(local), remote)
            self.v.rpc("apps.launch", {"bundle_id": self.a.bundle_id})
            self.wait("Startknopf nach Neustart der App", lambda: "pd.start" in self.ids(), 90)
        self.tap("pd.start")
        # Der Verlauf wird als Bilder abgelegt. Ob der Desktop bedienbar ist, entscheidet dieser Schritt nicht.
        for i in range(self.a.guest_minutes * 2):
            time.sleep(30)
            self.shot(f"gast-{i * 30 + 30:04d}s")
            assert self.foreground(), "App ist nicht mehr im Vordergrund"
            if self.a.serial and i % 4 == 3:
                self.v.get(f"{path}/Documents/konsole.log", str(self.out / "konsole.log"))
        # Ein schwarzes Bild ist kein Ergebnis. Schwarz mit Werkzeugleiste ergibt ein sehr kleines JPEG.
        # Ein stehendes Bild ist mit dem Schnellstart normal, deshalb zaehlt die Groesse und nicht die Aenderung.
        if max(p.stat().st_size for p in self.out.glob("gast-*.jpg")) < 60000:
            raise Blocked(f"App laeuft mit Gast, das Bild blieb {self.a.guest_minutes} Minuten schwarz")
        return "Gast zeigt ein Bild, Inhalt am Foto pruefen"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--ipa", required=True); p.add_argument("--sha256", required=True)
    p.add_argument("--bundle-id", required=True); p.add_argument("--app-dir", required=True)
    p.add_argument("--port", type=int, default=4456); p.add_argument("--out", required=True)
    p.add_argument("--start-id", default="pd.title", help="accessibilityIdentifier der Startansicht")
    p.add_argument("--serial", action="store_true", help="serielle Konsole des Gasts mitschreiben")
    p.add_argument("--guest"); p.add_argument("--guest-minutes", type=int, default=30)
    r = Run(a := p.parse_args())
    r.step("Pruefsumme der IPA", r.checksum)
    r.step("Telefon erreichbar", r.reachable)
    r.step("Installieren", r.install)
    r.step("Startansicht", r.launch)
    r.step("Nach 30 s im Vordergrund", r.stays)
    r.step("Gegenprobe Home-Bildschirm", r.home_is_rejected)
    if a.guest:
        r.step("PureDarwin in der App", r.guest)
    (r.out / "vphone.json").write_text(json.dumps({"ipa_sha256": a.sha256, "bundle_id": a.bundle_id, "steps": r.steps}, indent=2), "utf-8")
    return 0 if all(s["result"] == "PASS" for s in r.steps) else 1


if __name__ == "__main__":
    sys.exit(main())
