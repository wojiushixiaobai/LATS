# SPDX-License-Identifier: GPL-2.0-only
"""Compare AArch64 TB entry states with and without native ADDI.D lowering."""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from itertools import zip_longest
from pathlib import Path


def run_guest(kernel, enabled):
    log = kernel.with_suffix(".log")
    env = os.environ.copy()
    env.pop("LATS_AARCH64_LATA", None)
    if enabled:
        env["LATS_AARCH64_LATA"] = "1"
    guest = subprocess.run(
        [sys.argv[1], "-machine", "virt", "-cpu", "cortex-a57",
         "-accel", "tcg", "-nodefaults", "-display", "none",
         "-semihosting", "-kernel", str(kernel),
         "-d", "op_opt,cpu,nochain", "-D", str(log)],
        env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=10,
    )
    trace = log.read_text()
    if guest.returncode or b"State OK" not in guest.stdout.splitlines():
        sys.exit(f"enabled={enabled} exit={guest.returncode}: "
                 f"{guest.stdout!r}\n{trace[-2000:]}")

    # Check dependent writes and both versions of the patched block.
    ops = re.findall(r"^ lata_addi (\S+)", trace, re.MULTILINE)
    expected = ["x1,x0,$0x7ff", "x2,x1,$0xfffffffffffff800",
                "x17,x2,$0x2", "x17,x17,$0xffffffffffffffff", "x18,x17,$0x8",
                "x11,x5,$0x1", "x11,x5,$0x2"] if enabled else []
    fallback = ("x21,x2,$0x7", "x22,x21,$0x8", "x24,x23,$0x9",
                "x25,x2,$0xa", "x26,x25,$0xb",
                "x15,x2,$0x800", "x16,x2,$0x1", "x3,x2,$0x3")
    if ops != expected or any(f" add_i64 {args} " not in trace
                              for args in fallback):
        sys.exit(f"enabled={enabled} unexpected lowering: {ops}\n{trace}")

    # Exclude host addresses and IR. Keep PC, X0-X30, SP and PSTATE.
    states = re.findall(r"^ PC=.*?^PSTATE=[^\n]+", trace, re.M | re.S)
    if not states or sum("PC=0000000040081000" in s for s in states) != 2:
        sys.exit(f"Missing execution of patched TB:\n{trace}")
    return states


if not shutil.which("clang") or not shutil.which("ld.lld"):
    print("AArch64 differential test requires clang and ld.lld")
    sys.exit(77)

with tempfile.TemporaryDirectory() as directory:
    kernel = Path(directory) / "guest.elf"
    source = Path(__file__).with_name("lata-a64.S")
    subprocess.run(
        ["clang", "--target=aarch64-none-elf", "-nostdlib", "-fuse-ld=lld",
         "-Wl,-Ttext=0x40080000", str(source), "-o", str(kernel)],
        check=True, timeout=10,
    )
    baseline = run_guest(kernel, False)
    candidate = run_guest(kernel, True)
    for index, (ref, got) in enumerate(zip_longest(baseline, candidate)):
        if ref != got:
            sys.exit(f"TB {index} differs:\nTCG:\n{ref}\nCandidate:\n{got}")
    print(f"{len(baseline)} matching TB entries")
