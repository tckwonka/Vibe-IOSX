#!/usr/bin/env python3
"""Traegt unsere Dateien in UTMs Xcode-Projekt ein, indem es die Eintraege einer Nachbardatei nachbildet."""
import hashlib, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
path = root / "UTM.xcodeproj/project.pbxproj"
s = path.read_text(encoding="utf-8")


def uid(*parts):
    return hashlib.sha256("|".join(parts).encode()).hexdigest()[:24].upper()


def add(neighbour, name, relpath, phase, targets, filetype, pick=0):
    """Registriert relpath in denselben Build-Phasen wie neighbour (targets: Indizes der Vorkommen)."""
    global s
    ref_old = re.findall(r"\t\t(\w{24}) /\* %s \*/ = \{isa = PBXFileReference;" % re.escape(neighbour), s)[pick]
    ref = uid("ref", relpath)
    line = f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {filetype}; name = {name}; path = {relpath}; sourceTree = SOURCE_ROOT; }};\n'
    s = s.replace("/* End PBXFileReference section */", line + "/* End PBXFileReference section */")
    group = f"\t\t\t\t{ref_old} /* {neighbour} */,\n"
    assert s.count(group) == 1, neighbour
    s = s.replace(group, group + f"\t\t\t\t{ref} /* {name} */,\n")
    builds = re.findall(r"\t\t(\w{24}) /\* %s in %s \*/ = \{isa = PBXBuildFile; fileRef = %s [^\n]*" % (re.escape(neighbour), phase, ref_old), s)
    phases = sorted(builds, key=lambda b: s.index(f"\t\t\t\t{b} /* {neighbour} in {phase} */,"))
    for i in targets:
        old, new = phases[i], uid("build", relpath, str(i))
        s = s.replace("/* End PBXBuildFile section */", f"\t\t{new} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};\n/* End PBXBuildFile section */")
        entry = f"\t\t\t\t{old} /* {neighbour} in {phase} */,\n"
        assert s.count(entry) == 1
        s = s.replace(entry, entry + f"\t\t\t\t{new} /* {name} in {phase} */,\n")


D = "Platform/iOS/PureDarwin"
if "PureDarwinGuest.swift" not in s:
    # UTMExternalSceneDelegate.swift steht in den Targets iOS, iOS-SE und iOS-Remote (in dieser Reihenfolge)
    for f in ("ExternalDisplayDeck", "PureDarwinExchange", "PureDarwinGuest", "PureDarwinHomeView"):
        add("UTMExternalSceneDelegate.swift", f + ".swift", f"{D}/{f}.swift", "Sources", (0, 1), "sourcecode.swift")
    # qemu liegt in den Ressourcen von iOS, macOS und SE; nur die iOS-Phasen verwenden
    res = [m.group(1) for m in re.finditer(r"\t\t\t\t(\w{24}) /\* qemu in Resources \*/,", s)]
    ios = []
    for i, b in enumerate(res):
        block = s[s.rindex("isa = PBXResourcesBuildPhase", 0, s.index(f"\t\t\t\t{b} /* qemu in Resources */,")):s.index(f"\t\t\t\t{b} /* qemu in Resources */,") + 6000]
        block = block[:block.index("};")]
        if "Settings.bundle" in block:
            ios.append(i)
    add("qemu", "PureDarwinData", f"{D}/PureDarwinData", "Resources", ios, "folder")
    # Tests nur im iOS-Testbundle
    n = [m.start() for m in re.finditer(r"\t\t\t\t\w{24} /\* UTMRegistryTests.swift in Sources \*/,", s)]
    names = []
    for m in re.finditer(r"\t\t(\w{24}) /\* (UTMTests(?:-iOS)?) \*/ = \{\n\t\t\tisa = PBXNativeTarget;.*?buildPhases = \((.*?)\);", s, re.S):
        names.append((m.group(2), re.search(r"(\w{24}) /\* Sources \*/", m.group(3)).group(1)))
    order = sorted(names, key=lambda x: s.index(f"\t\t{x[1]} /* Sources */ = {{"))
    add("UTMRegistryTests.swift", "PureDarwinTests.swift", "Tests/PureDarwin/PureDarwinTests.swift", "Sources",
        ([i for i, x in enumerate(order) if x[0] == "UTMTests-iOS"]), "sourcecode.swift")
    # VMLibraryFlowTests.swift gibt es zweimal (macOS, iOS); die zweite Datei gehoert zum iOS-UI-Test
    add("VMLibraryFlowTests.swift", "PureDarwinUITests.swift", "Tests/PureDarwin/PureDarwinUITests.swift", "Sources", (0,), "sourcecode.swift", pick=1)
    path.write_text(s, encoding="utf-8", newline="\n")
print("Projektdatei:", s.count("PureDarwin"), "Eintraege")
