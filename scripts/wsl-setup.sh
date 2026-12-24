#!/bin/bash
# Einmalige Einrichtung der Build-Umgebung in WSL (als root, wiederholbar).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
command -v nix >/dev/null || { apt-get update -qq; apt-get install -y -qq nix-setup-systemd git zstd >/dev/null; }
mkdir -p /etc/nix
grep -q 'flakes' /etc/nix/nix.conf 2>/dev/null || echo 'experimental-features = nix-command flakes' >> /etc/nix/nix.conf
systemctl restart nix-daemon
nix --version
SRC=/root/PureDarwin; REV=${1:?Commit angeben}
[ -d $SRC/.git ] || git clone -q --filter=blob:none https://github.com/PureDarwin/PureDarwin.git $SRC
cd $SRC; git fetch -q origin; git checkout -q --detach "$REV"; git submodule update -q --init --recursive
git log -1 --format='%H %cs %s'
