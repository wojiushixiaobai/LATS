/* SPDX-License-Identifier: GPL-2.0-only */
.global _start
_start:
	/* Split the little-endian value across two pages (3 + 5 bytes). */
	mov	x2, #0x40200000
	sub	x3, x2, #3
	ldr	x4, =0x8877665544332211
	str	x4, [x3]
	ldur	x5, [x2, #-8]
	lsl	x6, x4, #40
	cmp	x5, x6
	b.ne	failed
	ldr	x5, [x2]
	cmp	x5, x4, lsr #24
	b.ne	failed
	ldr	x5, [x3]
	cmp	x5, x4
	b.ne	failed

	mov	x6, #5000
	mov	x7, #0
1:
	add	x7, x7, #1
	sub	x6, x6, #1
	cbnz	x6, 1b
	mov	x8, #5000
	cmp	x7, x8
	b.ne	failed

	str	x6, [x2]
2:
	ldxr	x7, [x2]
	add	x7, x7, #1
	stxr	w8, x7, [x2]
	cbnz	w8, 2b
	ldr	x9, [x2]
	cmp	x9, #1
	b.ne	failed

	/* Map RAM identically, leaving the alias at 0x80000000 invalid. */
	adr	x10, vectors
	msr	vbar_el1, x10
	adr	x10, level1
	msr	ttbr0_el1, x10
	mov	x11, #0xff
	msr	mair_el1, x11
	ldr	x11, =0x803519	/* EPD1, 4 KiB, inner shareable WB, 39-bit VA */
	msr	tcr_el1, x11
	dsb	ish
	isb
	mrs	x11, sctlr_el1
	orr	x11, x11, #1
	msr	sctlr_el1, x11
	isb

	/* Read the word just incremented via its initially unmapped alias. */
	mov	x12, #0x80200000
	mov	x13, #0
	mov	x14, #0
	mov	x15, #0x8000000000000000
	b	produce_flags
produce_flags:
	subs	x15, x15, #1
	b.ne	retry
	b	failed
retry:
	ldr	x14, [x12]
	mrs	x16, nzcv
	adc	x17, xzr, xzr
	mov	x18, #0x30000000
	cmp	x16, x18
	b.ne	failed
	cmp	x17, #1
	b.ne	failed
	cmp	x14, #1
	b.ne	failed
	cmp	x13, #1
	b.ne	failed

	mov	x0, #4		/* SYS_WRITE0 */
	adr	x1, message
	hlt	#0xf000
	adr	x1, success
	b	exit
failed:
	adr	x1, failure
exit:
	mov	x0, #0x18	/* SYS_EXIT */
	hlt	#0xf000

.balign 8
success: .quad 0x20026, 0
failure: .quad 0x20026, 1
message: .asciz "SoftMMU OK\n"

.ltorg
.balign 2048
vectors:
	.space	0x200		/* Synchronous exception from EL1h */
	cbnz	x13, failed
	add	x13, x13, #1
	mrs	x19, elr_el1
	adr	x20, retry
	cmp	x19, x20
	b.ne	failed
	mrs	x19, far_el1
	cmp	x19, x12
	b.ne	failed
	mrs	x19, esr_el1
	lsr	x20, x19, #26
	cmp	x20, #0x25	/* Data abort at current EL */
	b.ne	failed
	and	x19, x19, #0x7f
	cmp	x19, #5		/* Read, level 1 translation fault */
	b.ne	failed
	mrs	x19, spsr_el1
	ubfx	x19, x19, #28, #4
	cmp	x19, #3		/* C and V set before the fault */
	b.ne	failed

	/* Reuse the RAM block descriptor and retry at the original ELR. */
	ldr	x20, [x10, #8]
	str	x20, [x10, #16]
	dsb	ishst
	tlbi	vmalle1
	dsb	ish
	isb
	eret

.balign 4096
level1:
	.quad	0, 0x40000701	/* 1 GiB RAM block, AF, inner shareable */
	.space	4096 - 16
