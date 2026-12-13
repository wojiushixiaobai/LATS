#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Usage: test-aarch64-linux.sh LATS-AARCH64 DEBIAN-ARM64-DVD-1.iso
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bsdtar -C "$work" -xf "$2" install.a64/vmlinuz install.a64/initrd.gz
(
    cd "$work/install.a64"
    sha256sum -c <<'SUMS'
0c57da85c644612106cba32d3528151c73b752ad72eb0f20b898f677406e5e65  vmlinuz
25043bd5f0cc587aa7d55ba2f2e2a26df72bcbd82accb8905c0435439a9e501b  initrd.gz
SUMS
)

# Append a second initramfs archive without unpacking the installer.
install -m 755 "$(dirname "$0")/aarch64-linux-init.sh" "$work/probe"
(
    cd "$work"
    touch -d @0 probe
    cat install.a64/initrd.gz
    echo probe | cpio --reproducible -R 0:0 -o -H newc | gzip -n
) >"$work/test.gz"
sha256sum "$work/test.gz" "$1"

for n in 1 2; do
    expected=0
    if [ "$n" = 2 ]; then
        expected=0-1
    fi
    echo "Booting with $n vCPU(s)"
    timeout 180 "$1" -M virt -cpu cortex-a57 -accel tcg,thread=multi \
        -smp "$n" -m 1024 -nodefaults -display none -serial stdio \
        -kernel "$work/install.a64/vmlinuz" -initrd "$work/test.gz" \
        -append 'console=ttyAMA0 rdinit=/probe panic=0 nokaslr' 2>&1 |
        tr -d '\r' | tee "$work/serial"
    grep -Fxq "CPU online=$expected" "$work/serial"
    grep -Fxq 'Memory OK' "$work/serial"
    grep -Fq 'reboot: Power down' "$work/serial"
done
