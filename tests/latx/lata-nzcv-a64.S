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
	verify
	.endm
	.macro	verify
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
	.macro	logic insn:vararg
	/* Seed C and V, and start a new TB for LATA lowering. */
	mov	x2, #-1
	msr	nzcv, x6
	b	1f
1:
	\insn
	b.vs	failed
	verify
	.endm
	.macro	width dst, lhs, rhs, last, zr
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
	check	\op, \dst, \lhs, #1, lsl, 0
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
	mov	x6, #0x30000000
	logic	ands \dst, \lhs, \rhs
	logic	bics \dst, \lhs, \rhs
	logic	ands \dst, \lhs, #0xff
	logic	ands \dst, \lhs, #0x3c0
	logic	tst \lhs, \rhs
	logic	bics \zr, \lhs, \rhs
	logic	ands \dst, \lhs, \rhs, ror #\last
	logic	bics \dst, \lhs, \rhs, asr #\last
	.endm
	width	w2, w0, w1, 31, wzr
	width	x2, x0, x1, 63, xzr
	/* Keep the three producers adjacent, then check both intermediates. */
	.macro	chain first, other
	adcs	\first\()12, \first\()0, \first\()1
	sbcs	\other\()13, \other\()12, \other\()1
	adcs	\first\()2, \first\()13, \first\()0
	ldp	x4, x5, [x9], #16
	.set	offset, offset + 16
	eor	x4, x4, x12
	eor	x5, x5, x13
	orr	x4, x4, x5
	cbnz	x4, failed
	verify
	.endm
	mov	x6, #0x20000000
	.irp	seed, xzr, x6
	msr	nzcv, \seed
	chain	w, x
	msr	nzcv, \seed
	chain	x, w
	.endr
	add	x10, x10, #(offset + 48)
	eor	x4, x10, x11
	cbnz	x4, next
	/* One row per NZCV value and condition, in encoding order. */
	.macro	expect reg
	ldr	x13, [x9], #8
	eor	x13, x13, \reg
	cbnz	x13, bad_condition
	.endm
	adr	x9, conditions
	mov	x0, #3
	mov	x1, #-1
	mov	x14, #16
conditions_next:
	.irp	cc,eq,ne,cs,cc,mi,pl,vs,vc,hi,ls,ge,lt,gt,le,al,nv
	mov	x10, x9
	ldr	x12, [x9], #8
	msr	nzcv, x12
	mov	x2, #1
	b.\cc	1f
	mov	x2, #0
1:
	expect	x2
	csel	x2, x0, x1, \cc
	expect	x2
	csinc	w2, w1, w0, \cc
	expect	x2
	csinv	x2, x1, x0, \cc
	expect	x2
	csneg	w2, w1, w0, \cc
	expect	x2
	.ifnc	\cc, al
	.ifnc	\cc, nv
	cset	w2, \cc
	expect	x2
	csetm	x2, \cc
	expect	x2
	cinc	x2, x0, \cc
	expect	x2
	cinv	w2, w0, \cc
	expect	x2
	cneg	x2, x0, \cc
	expect	x2
	.endif
	.endif
	mrs	x2, nzcv
	expect	x2
	ccmp	xzr, #1, #5, \cc
	mrs	x2, nzcv
	expect	x2
	msr	nzcv, x12
	ccmn	w1, #1, #10, \cc
	mrs	x2, nzcv
	expect	x2
	add	x9, x10, #144
	.endr
	sub	x14, x14, #1
	cbnz	x14, conditions_next
	adr	x1, message
	adr	x6, success
	b	report
bad_condition:
	add	x1, x10, #112
	adr	x6, failure
	b	report
failed:
	add	x1, x10, #offset
	adr	x6, failure
report:
#ifdef __linux__
	/* Linux write(1, message, length) and exit(status). */
	mov	x2, #0
1:
	ldrb	w3, [x1, x2]
	cbz	w3, 2f
	add	x2, x2, #1
	b	1b
2:
	mov	x0, #1
	mov	x8, #64
	svc	#0
	ldr	x0, [x6, #8]
	mov	x8, #93
	svc	#0
#else
	mov	x0, #4
	hlt	#0xf000
	mov	x0, #0x18
	mov	x1, x6
	hlt	#0xf000
#endif
.balign 8
success: .quad 0x20026, 0
failure: .quad 0x20026, 1
message: .asciz "NZCV OK\n"
.balign 8
conditions:
	.incbin "conditions.bin"
vectors:
	.incbin "nzcv.bin"
vectors_end:
