# Versuch: Werkzeug fuer den dyld shared cache aus PureDarwin, fuer ARM64 angepasst.
# Ohne Objective-C-Bibliotheken entsteht dort eine leere Nur-Lese-Region, die der Kernel als unsigniert ablehnt.
let
  f = builtins.getFlake "git+file:///root/PureDarwin?submodules=1";
  pkgs = f.inputs.nixpkgs.legacyPackages.x86_64-linux;
in
(pkgs.callPackage (f + "/nix/pkgs/toolchain/pd-cache-builder.nix") { llvmPackages = pkgs.llvmPackages_19; }).overrideAttrs (o: {
  prePatch = (o.prePatch or "") + ''
    chmod -R u+w ../..; f=../../src/Libraries/dyld4/upstream/cache_builder/SubCache.cpp
    sed -i '/^void SubCache::addReadOnlyChunk/,/^}/s/if ( config.layout.discontiguous.has_value() )/if ( config.layout.discontiguous.has_value() || chunk->cacheVMSize.rawValue() == 0 )/' "$f"
    grep -q 'chunk->cacheVMSize.rawValue() == 0 )' "$f"
  '';
})
