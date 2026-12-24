#!/bin/bash
# Versuch: legt einen dyld shared cache (ARM64) in ein fertiges Image. Aufruf: wsl-add-cache.sh <image> <cache-builder>
set -euo pipefail
IMG=$1; B=$2; T=$(mktemp -d)
read -r START SIZE < <(sgdisk -p "$IMG" 2>/dev/null | awk '/ext4 Root|Darwin/ {print $2, $3-$2+1}' | tail -1)
echo "Root ab Sektor $START, $SIZE Sektoren"
dd if="$IMG" of="$T/root.ext4" bs=1M iflag=skip_bytes,count_bytes skip=$((START*512)) count=$((SIZE*512)) conv=sparse status=none
mkdir "$T/r"; mount -o loop,ro "$T/root.ext4" "$T/r"
"$B/bin/pd-cache-builder" -root "$T/r" -output "$T/out" -arch arm64 > "$T/log" 2>&1 || { tail -5 "$T/log"; umount "$T/r"; exit 1; }
for i in 1 2 3 4 5 6 7 8 9 10; do umount "$T/r" 2>/dev/null && break; sleep 1; done; ! mountpoint -q "$T/r"
grep "wrote" "$T/log"; echo "nicht im Cache: $(grep -c 'not placed' "$T/log")"; grep "not placed" "$T/log" | grep -v "Depends on ineligible\|find dependency" | cut -c1-260 | sort -u | head -20
F=$(find "$T/out" -name dyld_shared_cache_arm64)
# Der Kernel nimmt den Cache nur mit SF_RESTRICTED an; ext4 haelt das Flag in trusted.bsdflags (wie image.nix beim Aux-KC)
printf '\000\000\010\000' > "$T/restricted"
printf 'mkdir /System/Library/dyld\ncd /System/Library/dyld\nwrite %s dyld_shared_cache_arm64\nset_inode_field dyld_shared_cache_arm64 uid 0\nset_inode_field dyld_shared_cache_arm64 gid 0\nset_inode_field dyld_shared_cache_arm64 mode 0100755\nea_set -f %s dyld_shared_cache_arm64 trusted.bsdflags\nls -l\n' "$F" "$T/restricted" > "$T/cmd"
debugfs -w -R 'rm /System/Library/dyld/dyld_shared_cache_arm64' "$T/root.ext4" 2>/dev/null || true
debugfs -w -f "$T/cmd" "$T/root.ext4" 2>&1 | tail -4; e2fsck -fn "$T/root.ext4" | tail -2
dd if="$T/root.ext4" of="$IMG" bs=1M oflag=seek_bytes seek=$((START*512)) conv=notrunc status=none
rm -rf "$T"
