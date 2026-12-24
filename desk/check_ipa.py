#!/usr/bin/env python3
"""Prueft die IPA von VibeDesk: eine App, Geraeteplattform, arm64, Bundle-ID, Bruecke enthalten."""
import argparse, hashlib, json, os, plistlib, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import zipfile
from check_ipa import macho

p = argparse.ArgumentParser(); p.add_argument("ipa"); p.add_argument("--out"); a = p.parse_args()
z = zipfile.ZipFile(a.ipa)
assert z.testzip() is None, "ZIP beschaedigt"
assert {n.split("/")[1] for n in z.namelist() if n.count("/") > 1} == {"VibeDesk.app"}, "erwartet genau eine App"
root = "Payload/VibeDesk.app/"
info = plistlib.loads(z.read(root + "Info.plist"))
exe = macho(z.read(root + info["CFBundleExecutable"]))
assert info["CFBundleIdentifier"] == "io.github.vibeiosx.desk", info["CFBundleIdentifier"]
assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"] and exe["cpu"] == 0x0100000C and exe["platform"] == 2, f"falsche Plattform {exe}"
assert {root + "bridge.js", root + "page.js"} <= set(z.namelist()), "Browser-Bruecke fehlt"
r = {"bundle_id": info["CFBundleIdentifier"], "version": info["CFBundleShortVersionString"], "min_ios": info["MinimumOSVersion"], "sdk": info.get("DTSDKName"), **exe,
     "sha256": hashlib.sha256(open(a.ipa, "rb").read()).hexdigest(), "size": os.path.getsize(a.ipa), "project_sha": os.environ.get("GITHUB_SHA"), "run_id": os.environ.get("GITHUB_RUN_ID")}
print(json.dumps(r, indent=2))
if a.out:
    json.dump(r, open(a.out, "w"), indent=2)
