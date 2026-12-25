# PureDarwins Desktop-Image (image-arm64-virt-full), zugeschnitten auf das iPhone:
# ohne Wine und Compiler (LLVM bleibt, Mesa braucht es), mit deutscher Sprache und Tastatur und ohne Fehlersuch-Ausgaben beim Boot.
# Aufruf ueber scripts/wsl-build-phone.sh
{ flake
, drop ? [ "wine" "clang" "cmake" "meson" "fluid-soundfont" ]
, language ? "de"
, region ? "de_DE"
, keyboard ? "German"
, bootArgs ? "debug=0x218 -nogzalloc_mode keepsyms=1 serial=3 gopconsole=1 -noprogress slto_us=10000000 tlto_us=10000000 no_lock_timeouts=1"
}:
let
  packages = (builtins.getFlake flake).packages.x86_64-linux;
  nameOf = p: p.pname or p.name;
  # Systemweite Vorgaben, wie sie auch die Einstellungen-App schreibt
  german = p: p.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      substituteInPlace $out/Library/Preferences/.GlobalPreferences.plist \
        --replace-fail "<string>en</string>" "<string>${language}</string><string>en</string>" \
        --replace-fail "<string>en_US</string>" "<string>${region}</string>"
      cat > $out/Library/Preferences/com.apple.HIToolbox.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>AppleCurrentKeyboardLayoutInputSourceID</key><string>com.apple.keylayout.${keyboard}</string></dict></plist>
PLIST
      chmod 644 $out/Library/Preferences/com.apple.HIToolbox.plist
    '';
  });
in packages.image-arm64-virt-full.override (old: {
  extraPackages = map (p: if builtins.match ".*locale-data.*" (nameOf p) != null then german p else p)
    (builtins.filter (p: !(builtins.any (d: builtins.match "puredarwin-${d}(-.*)?" (nameOf p) != null) drop)) old.extraPackages);
  imageFileName = "puredarwin-phone-arm64.img";
  inherit bootArgs;
})
