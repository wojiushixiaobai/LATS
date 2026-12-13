/* SPDX-License-Identifier: GPL-2.0-or-later */
/* System-mode adaptation of LATA ir2/ir2-assemble.c. */
#ifndef LOONGARCH64_LATA_IR2_H
#define LOONGARCH64_LATA_IR2_H

typedef enum LataOpcode {
#define FORMAT(name, bits, ...) name
#include "lata-formats.inc"
#undef FORMAT
} LataOpcode;

typedef struct LataInsn {
    LataOpcode opcode;
    uint32_t operands[4];
} LataInsn;

static inline uint32_t lata_assemble(const LataInsn *insn)
{
    enum {
#define FIELD(name, ...) name
#include "lata-fields.inc"
#undef FIELD
    };
    static const struct {
        uint8_t start, width, high_start, high_width;
    } fields[] = {
#define FIELD(name, ...) [name] = { __VA_ARGS__ }
#include "lata-fields.inc"
#undef FIELD
    };
    static const struct {
        uint32_t bits;
        uint8_t fields[4];
    } formats[] = {
#define FORMAT(name, bits, ...) [name] = { bits, { __VA_ARGS__ } }
#include "lata-formats.inc"
#undef FORMAT
    };
    uint32_t word = formats[insn->opcode].bits;

    /* Only concrete host instructions reach the assembler. */
    assert(word != 0 && insn->opcode != LISA_ILL);
    for (int i = 0; i < 4; i++) {
        unsigned f = formats[insn->opcode].fields[i];
        uint32_t value = insn->operands[i];

        if (f == OPD_INVALID) {
            break;
        }
        word |= (value & ((1u << fields[f].width) - 1)) << fields[f].start;
        if (fields[f].high_width) {
            value >>= fields[f].width;
            word |= (value & ((1u << fields[f].high_width) - 1))
                    << fields[f].high_start;
        }
    }
    return word;
}

#endif
