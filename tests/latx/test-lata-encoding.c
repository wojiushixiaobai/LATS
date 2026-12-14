/* SPDX-License-Identifier: GPL-2.0-or-later */
#include "qemu/osdep.h"
#include "tcg/loongarch64/lata-ir2.h"

int main(void)
{
    /* llvm-mc-19 --triple=loongarch64 -mattr=+lbt --show-encoding */
    static const struct {
        LataInsn insn;
        uint32_t expected;
    } cases[] = {
        { { LISA_ARMADD_W, { 0, 31, 14 } }, 0x00377c1e },
        { { LISA_ARMADD_W, { 31, 0, 0 } }, 0x003703f0 },
        { { LISA_ARMSUB_W, { 31, 0, 14 } }, 0x003783fe },
        { { LISA_ARMSUB_W, { 0, 31, 15 } }, 0x0037fc1f },
        { { LISA_X86ADD_D, { 0, 31 } }, 0x003f7c07 },
        { { LISA_X86ADD_D, { 31, 0 } }, 0x003f03e7 },
        { { LISA_X86SUB_D, { 31, 0 } }, 0x003f03eb },
        { { LISA_X86SUB_D, { 0, 31 } }, 0x003f7c0b },
        { { LISA_ARMMFFLAG, { 31, 57 } }, 0x005ce45f },
        { { LISA_ARMMFFLAG, { 0, 255 } }, 0x005ffc40 },
        { { LISA_ARMMTFLAG, { 12, 57 } }, 0x005ce46c },
        { { LISA_SETARMJ, { 31, 5 } }, 0x0036d41f },
        { { LISA_SETARMJ, { 0, 15 } }, 0x0036fc00 },
        { { LISA_SETARMJ, { 12, 0 } }, 0x0036c00c },
        { { LISA_MASKEQZ, { 31, 0, 1 } }, 0x0013041f },
        { { LISA_MASKNEZ, { 0, 31, 30 } }, 0x0013fbe0 },
    };

    for (size_t i = 0; i < ARRAY_SIZE(cases); i++) {
        g_assert_cmphex(lata_assemble(&cases[i].insn), ==, cases[i].expected);
    }
    return 0;
}
