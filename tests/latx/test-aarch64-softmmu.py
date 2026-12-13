# SPDX-License-Identifier: GPL-2.0-only
"""Run the SoftMMU guest on the boot CPU in both TCG threading modes."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


if not shutil.which("clang") or not shutil.which("ld.lld"):
    print("AArch64 SoftMMU test requires clang and ld.lld")
    sys.exit(77)

source = Path(__file__).with_name("softmmu-a64.S")
with tempfile.TemporaryDirectory() as directory:
    kernel = Path(directory) / "guest.elf"
    subprocess.run(
        ["clang", "--target=aarch64-none-elf", "-nostdlib", "-fuse-ld=lld",
         "-Wl,-Ttext=0x40080000", str(source), "-o", str(kernel)],
        check=True, timeout=10,
    )
    for thread in ("single", "multi"):
        guest = subprocess.run(
            [sys.argv[1], "-machine", "virt", "-cpu", "cortex-a57",
             "-accel", f"tcg,thread={thread}", "-smp", "2", "-nodefaults",
             "-display", "none", "-semihosting", "-kernel", str(kernel)],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=10,
        )
        if guest.returncode or b"SoftMMU OK" not in guest.stdout.splitlines():
            sys.exit(f"thread={thread} exited with {guest.returncode}: "
                     f"{guest.stdout!r}")
        print(f"thread={thread}: SoftMMU OK")
