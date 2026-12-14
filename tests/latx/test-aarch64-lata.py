# SPDX-License-Identifier: GPL-2.0-only
"""Compare AArch64 TB entry states with and without LATA integer lowering."""

import hashlib
import os
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from itertools import product, zip_longest
from pathlib import Path


def run_guest(kernel, enabled, thread=None, *, lbt=False, step=False,
              cmpbr=False, result=False, setarmj=False, vectors=False):
    log = kernel.with_suffix(".log")
    env = os.environ.copy()
    env.pop("LATS_AARCH64_LATA", None)
    env.pop("LATS_AARCH64_LBT", None)
    env["LATS_AARCH64_CMPBR"] = "1" if cmpbr else "0"
    env["LATS_AARCH64_RESULT_BRANCH"] = "1" if result else "0"
    env["LATS_AARCH64_SETARMJ"] = "1" if setarmj else "0"
    if lbt:
        env["LATS_AARCH64_LBT"] = "1"
    if enabled:
        env["LATS_AARCH64_LATA"] = "1"
    options = ["-accel", "tcg", "-d", "op_opt,cpu,nochain"]
    if step:
        options[1] += ",one-insn-per-tb=on"
    marker = b"State OK"
    if vectors:
        options = ["-accel", "tcg", "-d", "op_opt"]
        marker = b"NZCV OK"
    if thread:
        options = ["-accel", f"tcg,thread={thread}", "-smp", "2",
                   "-d", "op_opt"]
        marker = b"SMP OK"
    guest = subprocess.run(
        [sys.argv[1], "-machine", "virt", "-cpu", "cortex-a57",
         *options, "-nodefaults", "-display", "none",
         "-semihosting", "-kernel", str(kernel),
         "-D", str(log)],
        env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=10,
    )
    trace = log.read_text()
    if guest.returncode or marker not in guest.stdout.splitlines():
        sys.exit(f"enabled={enabled} exit={guest.returncode}: "
                 f"{guest.stdout!r}\n{trace[-2000:]}")

    # Linux LoongArch AT_HWCAP bits 11 (ARM) and 10 (x86).
    auxv = Path("/proc/self/auxv").read_bytes()
    hwcap = dict(struct.iter_unpack("QQ", auxv))[16]
    widths = set()
    if lbt and hwcap & (1 << 11):
        widths.add("0")
        if hwcap & (1 << 10):
            widths.add("1")
    matches = re.findall(r"^ lbt_(add|sub|adc) .*?,\$0x([01]) ", trace, re.M)
    ops = set(matches)
    expected = {(op, width) for width in widths
                for op in (["sub"] if thread else ["add", "sub", "adc"])}
    if ops != expected:
        sys.exit(f"{lbt=} {thread=} {ops=} {expected=}")

    if vectors:
        logic = re.findall(r"^ lata_(and\w*) ", trace, re.M)
        # AND #255 becomes ext8u. Nonzero shifts also keep the TCG path.
        lowered = ["and", "andc", "andi", "and", "andc"] * 2
        if logic != (lowered if enabled else []):
            sys.exit(f"{enabled=} unexpected logical ops: {logic}")
        # Four standalone ADCs and two chains starting at each width.
        # Without X LBT, every W after X starts a new chain.
        adc_count = 6 if "1" in widths else 10
        if any(matches.count(op) != (adc_count if op[0] == "adc" else 14)
               for op in expected):
            sys.exit(f"{lbt=} unexpected operand coverage: {matches}")
        return

    if not thread and widths:
        # Two mixed chains and three standalone carry instructions.
        counts = {"0": 4, "1": 5} if step else {"0": 2, "1": 3}
        if not step and "1" not in widths:
            # With only ARM LBT, the first W after X starts a new chain.
            counts["0"] += 1
        for width in widths:
            if matches.count(("adc", width)) != counts[width]:
                sys.exit(f"{step=} {width=} unexpected carry ops: {matches}")

    # Match the IR of the executed TB at each fixed result_branch PC.
    if not thread and setarmj and lbt and not step:
        before, marker, _ = trace.partition(f" PC={0x40083048:016x} ")
        block = before.rsplit("OP after optimization", 1)[-1]
        has_arm_lbt = bool(hwcap & (1 << 11))
        if not marker or (" lbt_setarmj " in block) != has_arm_lbt:
            sys.exit(f"SETARMJ 0x40083048 {has_arm_lbt=} mismatch")
        # W subtraction HI/LS TBs must fall back and not emit lbt_setarmj.
        syms = subprocess.check_output(["nm", str(kernel)], text=True)
        hils_pc = next(int(line.split()[0], 16)
                       for line in syms.splitlines()
                       if line.endswith(" w_hils_block"))
        for off in (0x00, 0x14, 0x1c, 0x24):
            before, marker, _ = trace.partition(f" PC={hils_pc + off:016x} ")
            block = before.rsplit("OP after optimization", 1)[-1]
            if not marker:
                sys.exit(f"missing w_hils_block TB at {hils_pc + off:#x}")
            if has_arm_lbt and " lbt_sub " not in block:
                sys.exit(f"expected lbt_sub at {hils_pc + off:#x}")
            if " lbt_setarmj " in block:
                sys.exit(f"unexpected lbt_setarmj at {hils_pc + off:#x}")
    if not thread and not setarmj:
        for start, branch, reg, cond in [
                (0x00, 0x04, "x23", "ne"), (0x0c, 0x18, "x24", "eq"),
                (0x3c, 0x44, None, "ne"), (0x48, 0x4c, None, "ne"),
                (0x50, 0x54, "x23", "eq"),
                (0x1000, 0x1000, None, "ne"),
                (0x1040, 0x1048, "x28", "ne"),
                (0x1080, 0x1088, None, "ne"),
                (0x10c0, 0x10c8, None, "eq")]:
            pc = 0x40083000 + (branch if step else start)
            before, marker, _ = trace.partition(f" PC={pc:016x} ")
            block = before.rsplit("OP after optimization", 1)[-1]
            source = f"i64 {reg}" if result and reg and not step else "i32 ZF"
            if not marker or f" brcond_{source},$0x0,{cond}," not in block:
                sys.exit(f"{pc=:#x} {step=} {result=} expected {source}")
        mipl_pc = next(int(line.split()[0], 16)
                       for line in subprocess.check_output(
                           ["nm", str(kernel)], text=True).splitlines()
                       if line.endswith(" result_mipl_block"))
        for off, br_off, reg, cond in [
                (0x00, 0x04, "x23", "lt"),
                (0x0c, 0x10, "x24", "ge"),
                (0x18, 0x1c, "x25", "ge"),
                (0x24, 0x2c, None, "lt")]:
            pc = mipl_pc + (br_off if step else off)
            before, marker, _ = trace.partition(f" PC={pc:016x} ")
            block = before.rsplit("OP after optimization", 1)[-1]
            if result and reg and not step:
                expect = f" brcond_i64 {reg},$0x0,{cond},"
            else:
                expect = " brcond_i32 NF,$0x0," + (
                    "lt," if cond == "lt" else "ge,")
            if not marker or expect not in block:
                sys.exit(f"MI/PL {pc=:#x} {step=} {result=} expected {expect}")

    # Check direct comparisons and their single-instruction TB fallback.
    if not thread:
        direct = set(re.findall(r"^ brcond_i64 x0,x1,(\w+),", trace, re.M))
        expected = {"eq", "ne", "geu", "ltu", "gtu", "leu",
                    "ge", "lt", "gt", "le"} if cmpbr and not step else set()
        if direct != expected:
            sys.exit(f"{cmpbr=} {step=} {direct=} {expected=}")
        if cmpbr and not step:
            # CMP W3,W1 feeds CSEL X10. X3 has only bit 32 set.
            select = re.search(
                r"^ ext32s_i64 tmp[0-9]+,x3 .*\n"
                r" ext32s_i64 tmp[0-9]+,x1 .*\n"
                r"(?: (?:----|mov_i64) .*\n|\n)*"
                r" movcond_i64 x10,\w+,\w+,x1,x0,eq ", trace, re.M)
            if not select:
                sys.exit("W CMP did not share signed CSEL inputs")
        if cmpbr and not step and "0" not in widths:
            # W branches must reuse both inputs of the flag subtraction.
            shared = re.search(
                r"^ sub_i32 NF,(tmp[0-9]+,tmp[0-9]+) .*"
                r"(?:\n(?! exit_tb).*)*?\n brcond_i32 \1,lt,", trace, re.M)
            if not shared:
                sys.exit("W CMP branch did not reuse NZCV operands")
        for reg in ("x21", "sp"):
            direct = re.search(rf"^ brcond_i64 {reg},tmp[0-9]+,leu,",
                               trace, re.M)
            if bool(direct) != (cmpbr and not step):
                sys.exit(f"{cmpbr=} {step=} unexpected CMP for {reg}")
        # Each CCMP HI literal uses the inverted unsigned predicate.
        masks = re.findall(r"^ setcond_i64 \w+,x0,x1,leu ", trace, re.M)
        if len(masks) != (16 if cmpbr and not step else 0):
            sys.exit(f"{cmpbr=} {step=} unexpected CCMP predicates: {masks}")
        for op in ("brcond_i64 sp,$0xfff,leu,", "brcond_i64 x21,$0xfff000,ne,",
                   "brcond_i64 x22,$0x0,gt,", "movcond_i64 x4,x0,x1,x0,x1,gtu",
                   "movcond_i64 x20,x2,x3,x2,x3,lt",
                   "brcond_i64 x2,x3,ge,"):
            if (f" {op}" in trace) != (cmpbr and not step):
                sys.exit(f"{cmpbr=} {step=} unexpected lowering for {op}")

    # Check dependent writes and both versions of the patched block.
    ops = re.findall(r"^ lata_addi (\S+)", trace, re.MULTILINE)
    reg_ops = re.findall(r"^ lata_(?!addi )([a-z]+) ", trace, re.MULTILINE)
    if step and (ops or reg_ops):
        sys.exit(f"{enabled=} unexpected single-instruction LATA ops")
    logic = ["and", "or", "xor", "andc", "orc"]
    expected_regs = logic + ["add"] + logic + ["add", "sub"]
    expected_regs += ["or", "andc", "xor", "and", "andc", "and", "andc"]
    expected_regs += ["andi", "ori", "xori", "andi"] * 2
    expected_regs += ["andi", "and", "and", "andi", "andc", "andc"]
    if thread:
        expected_regs = ["andi", "and"] * 64
        # The report TB is translated once after the first patch.
        expected_regs.insert(2, "andi")
    if reg_ops != (expected_regs if enabled and not step else []):
        sys.exit(f"enabled={enabled} unexpected register ops: {reg_ops}")
    if thread:
        expected = [f"x11,x10,${i:#x}" for i in range(1, 65)] if enabled else []
        if ops != expected:
            sys.exit(f"{thread=} {enabled=} unexpected patch sequence: {ops}")
        return

    expected = ["x1,x0,$0x7ff", "x2,x1,$0xfffffffffffff800",
                "x17,x2,$0x2", "x17,x17,$0xffffffffffffffff", "x18,x17,$0x8",
                "x16,x2,$0x2", "x19,x16,$0xffffffffffffffff", "x27,x19,$0x1",
                "lr,x29,$0x4", "x11,x5,$0x1", "x11,x5,$0x2",
                "x18,x17,$0x17", "x9,x6,$0x1", "x9,x9,$0xffffffffffffffff",
                "x10,x8,$0x1", "x11,x7,$0x1", "x14,x13,$0x4", "x15,lr,$0x4",
                "x17,lr,$0x5", "x18,x17,$0x6", "x21,x21,$0x123"] if enabled else []
    fallback = ("x21,x2,$0x7", "x22,x21,$0x8", "x24,x23,$0x9",
                "x25,x2,$0xa", "x26,x25,$0xb",
                "x15,x2,$0x800", "x3,x2,$0x3",
                "x16,x12,$0x11", "x18,x17,$0x12",
                "x12,x23,$0x13", "x14,x13,$0x14",
                "x15,x14,$0x15", "x17,x16,$0x16",
                "x20,x18,$0x18", "x25,x22,$0x19", "x26,x25,$0x1a",
                "x12,x7,$0x2", "x13,x12,$0x3",
                "x19,x18,$0x7", "x20,x19,$0x8")
    if not step and (ops != expected or any(
            f" add_i64 {args} " not in trace for args in fallback)):
        sys.exit(f"enabled={enabled} unexpected lowering: {ops}\n{trace}")

    # Exclude host addresses and IR. Keep PC, X0-X30, SP and PSTATE.
    states = re.findall(r"^ PC=.*?^PSTATE=[^\n]+", trace, re.M | re.S)
    if not states or sum("PC=0000000040081000" in s for s in states) != 2:
        sys.exit(f"Missing execution of patched TB:\n{trace}")
    return states


if not shutil.which("clang") or not shutil.which("ld.lld"):
    print("AArch64 differential test requires clang and ld.lld")
    sys.exit(77)


def build_guest(kernel, name, *, linux=False):
    source = Path(__file__).resolve().with_name(name)
    target = (["--target=aarch64-linux-gnu", "-static"] if linux else
              ["--target=aarch64-none-elf", "-Wl,-Ttext=0x40080000"])
    subprocess.run(
        ["clang", *target, "-nostdlib", "-fuse-ld=lld",
         str(source), "-o", str(kernel)],
        cwd=kernel.parent, check=True, timeout=10,
    )


def arithmetic(lhs, rhs, bits, sub, carry_in=None):
    modulus = 1 << bits
    sign = modulus >> 1
    a, b = lhs % modulus, rhs % modulus
    # SBC subtracts one extra unit when the incoming C is clear.
    adjust = 0 if carry_in is None else carry_in - int(sub)
    wide = (a - b if sub else a + b) + adjust
    result = wide % modulus
    carry = wide >= 0 if sub else wide >= modulus
    # Overflow means the exact signed result is outside the signed range.
    sa, sb = (a ^ sign) - sign, (b ^ sign) - sign
    exact = (sa - sb if sub else sa + sb) + adjust
    overflow = not -sign <= exact < sign
    flags = ((result >= sign) << 31 | (result == 0) << 30 |
             carry << 29 | overflow << 28)
    return result, flags


def build_conditions(path):
    with path.open("wb") as out:
        for flags in range(16):
            n, z, c, v = (bool(flags & bit) for bit in (8, 4, 2, 1))
            predicates = (z, c, n, v, c and not z, n == v, n == v and not z)
            for cc in range(16):
                # Both AL and NV are unconditional in A64.
                take = cc >= 14 or predicates[cc >> 1] != bool(cc & 1)
                values = [flags << 28, take, 3 if take else -1,
                          0xffffffff if take else 4, -1 if take else ~3,
                          0xffffffff if take else 0xfffffffd]
                if cc < 14:
                    values.extend([take, -take, 3 + take,
                                   0xfffffffc if take else 3,
                                   -3 if take else 3])
                values.extend([flags << 28, (8 if take else 5) << 28,
                               (6 if take else 10) << 28])
                msg = f"NZCV={flags:x} condition={cc:x}\n".encode()
                words = [x & ((1 << 64) - 1) for x in values]
                out.write(struct.pack("<14Q32s", *words,
                                      *([0] * (14 - len(words))), msg))


def build_vectors(path):
    edges = [0, 1, 2, 0x7fffffff, 0x80000000, 0xfffffffe, 0xffffffff,
             1 << 32, (1 << 63) - 1, 1 << 63, (1 << 64) - 2, (1 << 64) - 1]
    # Straddle the borrow and signed overflow thresholds of SUBS X.
    for imm in (1, 4095, 4095 << 12):
        for base in (0, 1 << 63):
            edges.extend([base + imm - 1, base + imm])
    edges = list(dict.fromkeys(edges))
    rng = random.Random(0xA64)
    pairs = list(product(edges, repeat=2))
    pairs.extend((rng.getrandbits(64), rng.getrandbits(64))
                 for _ in range(1024))
    with path.open("wb") as out:
        for index, (a, b) in enumerate(pairs):
            # Match the width macro in lata-nzcv-a64.S. At the maximum
            # shift, ASR yields -1 for negative inputs and 0 otherwise.
            values = [a, b]
            b8, b16, b32 = b & 255, b & 65535, b & 0xffffffff
            extended = (b8, ((b8 ^ 128) - 128) << 4,
                        b16, ((b16 ^ 32768) - 32768) << 4,
                        b32 << 4, (b32 ^ 0x80000000) - 0x80000000)
            for bits in (32, 64):
                last = bits - 1
                high = (b >> last) & 1
                for sub in (False, True):
                    for rhs in (b, b << last, high, -high, *extended,
                                0, 1, 4095, 4095 << 12):
                        values.extend(arithmetic(a, rhs, bits, sub))
                for sub, carry in product((False, True), (0, 1)):
                    values.extend(arithmetic(a, b, bits, sub, carry))
                mask = (1 << bits) - 1
                # ROR by bits - 1 rotates left by one. TST and BICS to
                # ZR leave the all-ones X2 sentinel intact.
                rotated = (b << 1) | high
                for rhs, discard in ((b, False), (~b, False), (255, False),
                                     (0x3c0, False), (b, True), (~b, True),
                                     (rotated, False),
                                     (0 if high else mask, False)):
                    value = a & rhs & mask
                    nz = ((value >> last) << 31) | ((value == 0) << 30)
                    values.extend(((1 << 64) - 1 if discard else value, nz))
            # ADCS -> SBCS -> ADCS. Pass on only the architectural C bit.
            widths = ((32, 64), (64, 32))
            for carry, (bits, other) in product((0, 1), widths):
                u, flags = arithmetic(a, b, bits, False, carry)
                v, flags = arithmetic(u, b, other, True, (flags >> 29) & 1)
                values.extend((u, v))
                values.extend(arithmetic(v, a, bits, False, (flags >> 29) & 1))
            msg = f"#{index} {a:016x} {b:016x}\n".encode()
            out.write(struct.pack("<178Q48s", *values, msg))
    return len(pairs)


with tempfile.TemporaryDirectory() as directory:
    kernel = Path(directory) / "guest.elf"
    conditions = kernel.with_name("conditions.bin")
    vectors = kernel.with_name("nzcv.bin")
    build_conditions(conditions)
    count = build_vectors(vectors)
    for table in (conditions, vectors):
        digest = hashlib.sha256(table.read_bytes()).hexdigest()
        print(f"{table.name} SHA256 {digest}")
    if len(sys.argv) == 3 and sys.argv[1] == "--linux-elf":
        build_guest(kernel, "lata-nzcv-a64.S", linux=True)
        shutil.copy(kernel, sys.argv[2])
        sys.exit(0)

    build_guest(kernel, "lata-a64.S")
    modes = list(product((False, True), repeat=3))
    state_modes = list(product((False, True), repeat=4))
    for step in (False, True):
        baseline = run_guest(kernel, False, step=step)
        for enabled, lbt, cmpbr, result in state_modes[1:]:
            candidate = run_guest(kernel, enabled, lbt=lbt, step=step,
                                  cmpbr=cmpbr, result=result)
            pairs = zip_longest(baseline, candidate)
            for index, (ref, got) in enumerate(pairs):
                if ref != got:
                    sys.exit(f"TB {index} differs:\nTCG:\n{ref}"
                             f"\nCandidate:\n{got}")
            print(f"{step=} {enabled=} {lbt=} {cmpbr=} "
                  f"{result=} {len(baseline)} TBs matched")
        if not step:
            candidate = run_guest(kernel, False, lbt=True, setarmj=True)
            for index, (ref, got) in enumerate(zip_longest(baseline, candidate)):
                if ref != got:
                    sys.exit(f"SETARMJ TB {index} differs:\nTCG:\n{ref}"
                             f"\nCandidate:\n{got}")
            print(f"step=False lbt=True setarmj=True "
                  f"{len(baseline)} TBs matched")
    build_guest(kernel, "lata-smp-a64.S")
    for thread in ("single", "multi"):
        for enabled, lbt, cmpbr in modes:
            run_guest(kernel, enabled, thread, lbt=lbt, cmpbr=cmpbr)
            print(f"{thread=} {enabled=} {lbt=} {cmpbr=} "
                  "64 patches verified")
    build_guest(kernel, "lata-nzcv-a64.S")
    for enabled, lbt, result in product((False, True), repeat=3):
        run_guest(kernel, enabled, lbt=lbt, result=result, vectors=True)
        print(f"{enabled=} {lbt=} {result=} 256 NZCV/condition pairs "
              f"and {count * 80} individual operations, "
              f"{count * 4} carry chains verified")
