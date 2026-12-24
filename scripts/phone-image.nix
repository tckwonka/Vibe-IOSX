# Das Wayland-Image von PureDarwin, zugeschnitten auf das iPhone: ohne Wine (Windows-Programme, startet hier nichts)
# und mit einem ruhigen Boot. Aufruf: nix build --impure --expr 'import ./phone-image.nix { flake = "/root/PureDarwin"; }'
{ flake, drop ? [ "wine" ], bootArgs ? null }:
let
  image = (builtins.getFlake flake).packages.x86_64-linux.image-arm64-virt-wayland;
  has = part: name: builtins.match ".*${part}.*" name != null;
in image.override (old: {
  extraPackages = builtins.filter (p: !(builtins.any (d: has d (p.pname or p.name)) drop)) old.extraPackages;
  imageFileName = "puredarwin-phone-arm64.img";
} // (if bootArgs == null then { } else { inherit bootArgs; }))
