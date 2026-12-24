#!/bin/bash
# Traegt den offiziellen PureDarwin-Binaercache ein. Schluessel stammt aus dem Upstream-Checkout.
set -euo pipefail
cd /root/PureDarwin
KEY=$(grep -h -oE 'hydra[^ "]*:[A-Za-z0-9+/=]{40,}' .github/workflows/*.yml | sort -u)
[ "$(wc -l <<<"$KEY")" = 1 ] && [ -n "$KEY" ] || { echo "Schluessel nicht eindeutig: $KEY"; exit 1; }
grep -q lab004 /etc/nix/nix.conf || printf 'extra-substituters = https://hydra.lab004.dev\nextra-trusted-public-keys = %s\n' "$KEY" >> /etc/nix/nix.conf
systemctl restart nix-daemon; echo "Cache-Schluessel $KEY"
