/* SPDX-License-Identifier: GPL-2.0-only */
.global _start
_start:
	adr	x10, vectors
	adrp	x11, vectors_end
	add	x11, x11, :lo12:vectors_end
	b	next
next:
	ldp	x0, x1, [x10]
	/* Compare the full X register even after a W write. */
	add	x9, x10, #16
	.set	offset, 16
	.macro	check op, dst, lhs, rhs, shift, amount
	.ifb	\shift
	\op	\dst, \lhs, \rhs
	.else
	\op	\dst, \lhs, \rhs, \shift #\amount
	.endif
	mrs	x3, nzcv
	adc	x7, xzr, xzr
	ldp	x4, x5, [x9], #16
	.set	offset, offset + 16
	ubfx	x8, x5, #29, #1
	eor	x7, x7, x8
	cbnz	x7, failed
	eor	x4, x4, x2
	eor	x5, x5, x3
	orr	x4, x4, x5
	cbnz	x4, failed
	.endm
	.macro	width dst, lhs, rhs, last
	.irp	op, adds, subs
	check	\op, \dst, \lhs, \rhs, lsl, 0
	check	\op, \dst, \lhs, \rhs, lsl, \last
	check	\op, \dst, \lhs, \rhs, lsr, \last
	check	\op, \dst, \lhs, \rhs, asr, \last
	check	\op, \dst, \lhs, w1, uxtb, 0
	check	\op, \dst, \lhs, w1, sxtb, 4
	check	\op, \dst, \lhs, w1, uxth, 0
	check	\op, \dst, \lhs, w1, sxth, 4
	check	\op, \dst, \lhs, w1, uxtw, 4
	check	\op, \dst, \lhs, w1, sxtw, 0
	check	\op, \dst, \lhs, #0, lsl, 0
	check	\op, \dst, \lhs, #4095, lsl, 0
	check	\op, \dst, \lhs, #4095, lsl, 12
	.endr
	mov	x6, #0x20000000
	.irp	op, adcs, sbcs
	msr	nzcv, xzr
	check	\op, \dst, \lhs, \rhs
	msr	nzcv, x6
	check	\op, \dst, \lhs, \rhs
	.endr
	.endm
	width	w2, w0, w1, 31
	width	x2, x0, x1, 63
	add	x10, x10, #(offset + 48)
	eor	x4, x10, x11
	cbnz	x4, next
	adr	x1, message
	adr	x6, success
	b	report
failed:
	add	x1, x10, #offset
	adr	x6, failure
report:
	mov	x0, #4
	hlt	#0xf000
	mov	x0, #0x18
	mov	x1, x6
	hlt	#0xf000
.balign 8
success: .quad 0x20026, 0
failure: .quad 0x20026, 1
message: .asciz "NZCV OK\n"
.balign 8
vectors:
	.incbin "nzcv.bin"
vectors_end:
