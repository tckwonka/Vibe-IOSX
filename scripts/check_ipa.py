#!/usr/bin/env python3
"""Prueft eine IPA (ZIP, eine App, Info.plist, Geraeteplattform, arm64) und schreibt build.json."""
import argparse, hashlib, json, os, plistlib, re, struct, sys, zipfile


def macho(data):
    magic, cpu, _, ftype, ncmds = struct.unpack_from("<IiiII", data)
    assert magic == 0xFEEDFACF, "kein duennes 64-Bit-Mach-O"
    off, platform, signed = 32, None, False
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, off)
        if cmd == 0x32:
            platform = struct.unpack_from("<I", data, off + 8)[0]
        signed |= cmd == 0x1D
        off += size
    return {"cpu": cpu, "platform": platform, "signature_blob": signed}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("ipa"); p.add_argument("--bundle-id"); p.add_argument("--variant", default=""); p.add_argument("--out")
    a = p.parse_args()
    z = zipfile.ZipFile(a.ipa)
    assert z.testzip() is None, "ZIP beschaedigt"
    apps = {m.group(1) for n in z.namelist() if (m := re.match(r"Payload/([^/]+\.app)/", n))}
    assert len(apps) == 1, f"erwartet genau eine App, gefunden {apps}"
    root = f"Payload/{apps.pop()}/"
    info = plistlib.loads(z.read(root + "Info.plist"))
    if a.bundle_id:
        assert info["CFBundleIdentifier"] == a.bundle_id, f"Bundle-ID {info['CFBundleIdentifier']}"
    assert info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "keine Geraete-App"
    binary = z.read(root + info["CFBundleExecutable"])
    exe = macho(binary)
    bad = set(re.findall(rb"<key>(dynamic-codesigning|platform-application|com\.apple\.private\.[\w.-]+)</key>", binary))
    assert not bad, f"Rechte, mit denen iOS den Start verweigert: {sorted(bad)}"
    assert exe["cpu"] == 0x0100000C and exe["platform"] == 2, f"falsche Plattform {exe}"
    pins = json.load(open(os.path.join(os.path.dirname(__file__), "..", "ios", "upstream.json")))
    fw = [n for n in z.namelist() if n.endswith("/" + pins["firmware"]["name"])]
    assert len(fw) == 1 and hashlib.sha256(z.read(fw[0])).hexdigest() == pins["firmware"]["sha256"], f"falsche UEFI-Firmware {fw}"
    r = {"bundle_id": info["CFBundleIdentifier"], "variant": a.variant, "version": info["CFBundleShortVersionString"],
         "min_ios": info["MinimumOSVersion"], "sdk": info.get("DTSDKName"), "xcode": info.get("DTXcode"),
         "executable": info["CFBundleExecutable"], **exe,
         "provisioned": root + "embedded.mobileprovision" in z.namelist(),
         "sha256": hashlib.sha256(open(a.ipa, "rb").read()).hexdigest(), "size": os.path.getsize(a.ipa),
         "project_sha": os.environ.get("GITHUB_SHA"), "run_id": os.environ.get("GITHUB_RUN_ID"),
         "engine": pins["commit"], "firmware": pins["firmware"]["sha256"]}
    if a.out:
        json.dump(r, open(a.out, "w"), indent=2)
    print(json.dumps(r, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, KeyError, zipfile.BadZipFile) as e:
        sys.exit(f"IPA-Pruefung fehlgeschlagen: {type(e).__name__}: {e}")
