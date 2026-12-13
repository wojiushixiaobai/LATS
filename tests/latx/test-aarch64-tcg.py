# SPDX-License-Identifier: GPL-2.0-only
"""Execute an AArch64 semihosting guest without a cross compiler."""

import struct
import subprocess
import sys
import tempfile
from pathlib import Path


with tempfile.TemporaryDirectory() as directory:
    kernel = Path(directory) / "kernel.bin"
    kernel.write_bytes(struct.pack(
        "<6I2Q",
        0xd2800080,  # mov x0, #4 (SYS_WRITE0)
        0x10000121,  # adr x1, message
        0xd45e0000,  # hlt #0xf000
        0xd2800300,  # mov x0, #0x18 (SYS_EXIT)
        0x10000041,  # adr x1, status
        0xd45e0000,  # hlt #0xf000
        0x20026, 0,  # status: ADP_Stopped_ApplicationExit, success
    ) + b"AArch64 OK\n\0")
    guest = subprocess.run(
        [sys.argv[1], "-machine", "virt", "-cpu", "cortex-a57",
         "-accel", "tcg", "-nodefaults", "-display", "none",
         "-semihosting", "-kernel", str(kernel)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=10,
    )
    if guest.returncode or b"AArch64 OK" not in guest.stdout:
        sys.exit(f"Guest exited with {guest.returncode}: {guest.stdout!r}")
