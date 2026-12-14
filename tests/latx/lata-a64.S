/* SPDX-License-Identifier: GPL-2.0-only */
.global _start
_start:
	adr	x20, vectors
	msr	vbar_el1, x20
	isb
	mov	x0, #-1
	cmp	x0, x0
	b	add_block

add_block:
	add	x1, x0, #2047
	b	sub_block
sub_block:
	sub	x2, x1, #2048
	b	chain
chain:
	add	x17, x2, #2
	sub	x17, x17, #1
	add	x18, x17, #8
	b	logic
logic:
	and	x12, x2, x18
	orr	x13, x2, x18
	eor	w14, w13, w12
	bic	x20, x13, x14
	orn	w10, w12, w12
	add	x12, x12, x18
	b	logic_widths
logic_widths:
	and	w3, w2, w18
	orr	w3, w3, w2
	eor	x3, x3, x13
	bic	w4, w13, w12
	orn	x4, x3, x4
	b	interrupted

/* Reject the entire prefix and suffix around the unsupported operation. */
interrupted:
	add	x21, x2, #7
	add	x22, x21, #8
	eor	x23, x22, x17, ror #1
	add	x24, x23, #9
	b	inverted
inverted:
	and	x3, x3, x4
	eon	x3, x3, x4
	orr	x3, x3, x4
	b	page_tail

/* The immediate exceeds the signed ADDI.D range. */
wide:
	add	x15, x2, #2048
	b	narrow
narrow:
	/* Wrap twice at 32 bits, then consume the zero-extended result. */
	add	w16, w2, #2
	sub	w19, w16, #1
	add	x27, x19, #1
	add	x28, x27, x18
	sub	w29, w28, w18
	add	x30, x29, #4
	b	mixed
mixed:
	add	x3, x2, #3
	adr	x4, data
	str	x3, [x4]
	ldr	x5, [x4]
	mrs	x6, nzcv
	/* ELR and ESR are captured before returning to resume. */
	svc	#42
resume:
	adr	x7, resume
	cmp	x7, x8
	b.ne	failed
	lsr	x9, x9, #26
	cmp	x9, #0x15
	b.ne	failed
	cbnz	x16, failed
	cbnz	x29, failed
	cmp	x30, #4
	b.ne	failed
	cmp	x12, #13
	b.ne	failed
	cmn	x13, #1
	b.ne	failed
	mov	x11, #0xffffffff
	cmp	x10, x11
	b.ne	failed
	sub	x11, x11, #6
	cmp	x14, x11
	b.ne	failed
	mvn	x11, x11
	cmp	x20, x11
	b.ne	failed
	mov	x14, #0x100000000
	add	x12, x14, #7
	cmp	x28, x12
	b.ne	failed
	cmp	x27, x14
	b.ne	failed
	cmp	x18, #7
	b.ne	failed
	cmn	x24, #5
	b.ne	failed
	cmp	x26, #19
	b.ne	failed
	cmp	x5, #1
	b.ne	failed
	mov	x14, #0x60000000
	cmp	x6, x14
	b.ne	failed
	b	flags
flags:
	orr	x12, x2, x18
	bics	x13, x12, x12
	eor	x14, x12, x13
	b	check_flags
check_flags:
	b.ne	failed
	cbnz	x13, failed
	cmn	x14, #1
	b.ne	failed
	mov	x10, #0
	b	patch
after:
	cbnz	x10, done
	cmp	x11, #2
	b.ne	failed
	mov	x10, #1
	/* Re-enter the same physical page with a different immediate. */
	adr	x12, patch
	ldr	w13, replacement
	str	w13, [x12]
	dc	cvau, x12
	dsb	ish
	ic	ivau, x12
	dsb	ish
	isb
	b	patch
done:
	cmp	x11, #3
	b.ne	failed
	/* Preserve each NZCV snapshot for the TB entry comparison. */
	mov	x1, #-1
	mov	x2, #1
	adds	w1, w1, w2
	mrs	x3, nzcv
	cbnz	x1, failed
	adc	x4, xzr, xzr
	subs	w2, wzr, w2
	b.cs	failed
	mov	w5, #0x7fffffff
	mov	w6, #1
	adds	w5, w5, w6
	b.vc	failed
	subs	w5, w5, w6
	mrs	x7, nzcv
	cmn	wzr, wzr
	b.ne	failed
	cmp	w6, w6
	svc	#42
	b.ne	failed
	mov	x10, #-1
	adds	x10, x10, x6
	mrs	x11, nzcv
	subs	x6, xzr, x6
	b.cs	failed
	mov	x12, #0x8000000000000000
	subs	x12, x12, x4
	b.vc	failed
	adds	x12, x12, x4
	mrs	x13, nzcv
	cmp	w6, w5
fault:
	ldr	x14, [x6]
	b.cc	failed
	adr	x15, fault
	cmp	x8, x15
	b.ne	failed
	lsr	x9, x9, #26
	cmp	x9, #0x25
	b.ne	failed
	/* Compare equal, then both orders across the W and X sign bits. */
	mov	x0, #1
	mov	x1, #1
	mov	x2, #3
	b	compare
compare:
	.irp	cc, eq, ne, hs, lo, hi, ls, ge, lt, gt, le, mi, pl, vs, vc
	cmp	w0, w1
	b.\cc	1f
	mrs	x3, nzcv
1:
	mrs	x4, nzcv
	cmp	x0, x1
	b.\cc	2f
	mrs	x5, nzcv
2:
	mrs	x6, nzcv
	.endr

	/* A non-adjacent branch must not reread the modified operand. */
	cmp	x0, x1
	mov	x7, x0
	mov	x0, x1
	b.eq	3f
	mrs	x8, nzcv
3:
	mov	x0, x7
	cmp	x0, x1, lsl #1
	b.hi	4f
	mrs	x9, nzcv
4:
	subs	x2, x2, #1
	b.eq	compared
	mov	x1, x0
	mov	x0, #0x8000000080000000
	cmp	x2, #2
	b.eq	compare
	mov	x0, #1
	b	compare
compared:
	mov	x12, #-1
	mov	x13, #0x80000000
	mov	x14, #0x8000000000000000
	b	w_and
w_and:
	ands	w12, w12, w13
	b.mi	w_bic
	b	failed
w_bic:
	bics	w13, w12, w13
	b.ne	failed
	/* W writes must clear the high half. */
	lsr	x15, x12, #32
	cbnz	x15, failed
	cbnz	x13, failed
	b	x_and
x_and:
	ands	x14, x14, x14
	b.pl	failed
x_bic:
	bics	x14, x14, x12
	b.mi	shifted
	b	failed
shifted:
	/* Neither end of the block can be rewritten around shifted BICS. */
	add	x16, x12, #17
	bics	x17, x16, x14, lsr #63
	add	x18, x17, #18
	b.eq	failed
	/* Force different WSP and SP results for the same immediate. */
	mov	x19, sp
	mov	x20, #0x100000000
	movk	x20, #4095
	mov	sp, x20
	b	imm_sp
imm_sp:
	cmp	wsp, #4095
	b.ne	failed
	cmp	sp, #4095
	b.ls	failed
	mov	sp, x19
	mov	x21, #0xfff000
	mov	x22, #0x80000000
	b	imm_shift
imm_shift:
	cmp	x21, #4095, lsl #12
	b.ne	failed
	cmp	w22, #1, lsl #12
	b.ge	failed
	cmp	x22, #0
	b.gt	imm_write
	b	failed
imm_write:
	mov	x22, #2
	/* SUBS writes the compared operand, so use its flags. */
	subs	x22, x22, #1
	b.ls	failed
	cmp	x21, #4095
	mov	x21, #0
	b.ls	failed
	mov	x23, #-1
	b	masks_w
masks_w:
	and	w24, w23, #0xfff
	orr	w25, w24, #0x800
	eor	w25, w25, #0x7f
	ands	w26, w25, #0x3c0
	b.eq	failed
masks_x:
	and	x24, x23, #0x3ff
	orr	x25, x24, #0x800
	eor	x25, x25, #0x1ff
	ands	x26, x25, #0x400
	b.ne	failed
	b	wide_mask
wide_mask:
	add	x12, x23, #19
	orr	x13, x12, #0x1000
	add	x14, x13, #20
	b	byte_mask
byte_mask:
	add	x15, x14, #21
	and	x16, x15, #0xff
	add	x17, x16, #22
	b	discard_mask
discard_mask:
	add	x18, x17, #23
	tst	x18, #0x1ff
	b.eq	failed
	mov	x19, sp
	b	sp_mask
sp_mask:
	add	x20, x18, #24
	orr	sp, x20, #0x800
	b	restore_sp
restore_sp:
	mov	sp, x19
	mov	x21, #0x8000000000000000
	mov	x22, #0x80000000
	mov	x23, #-1
	/* Seed C and V, then check that TST clears both. */
	mov	x24, #0x30000000
	msr	nzcv, x24
	b	tst_w
tst_w:
	tst	w21, w23
	b.ne	failed
	b.cs	failed
	b.vs	failed
	b	tst_x
tst_x:
	tst	x21, x23
	b.pl	failed
	tst	w23, #0x800
	b.eq	failed
	bics	wzr, w22, w21
	b.pl	failed
	bics	xzr, x21, x23
	b.ne	failed
	mov	x24, sp
	cmp	x24, x19
	b.ne	failed
	b	shifted_test
shifted_test:
	add	x25, x22, #25
	tst	x25, x23, lsr #1
	add	x26, x25, #26
	b.eq	failed
	mov	x0, #-1
	mov	x1, #1
	mov	x2, #0x80000000
	mov	x3, #0x100000000
	b	select
select:
	cmp	x0, x1
	csel	x4, x0, x1, hi
	cmp	w2, w1
	csinc	x5, x0, x1, ge
	cmp	x1, x0
	csinv	w6, w1, w2, hi
	cmp	w0, w1
	csneg	x7, x0, x1, lo
	cmp	w2, #1, lsl #12
	cset	x8, lt
	cmp	x3, #4095
	csetm	w9, gt
	cmp	w3, w1
	csel	x10, x1, x0, eq
	cmp	x0, x1
	csel	w0, w0, w1, le
	cmp	w2, w1
	csinc	w1, w2, w1, lt
	mrs	x11, nzcv
	b	select_sp
select_sp:
	mov	x12, sp
	mov	sp, x3
	cmp	wsp, #0
	cset	x13, eq
	cmp	sp, #4095
	csetm	x14, hi
	mov	sp, x12
	cmp	x0, x1
	csel	x15, x1, x2, al
	cmp	x0, x1
	csel	x16, x2, x1, nv
	cmp	w2, #1
	cset	w17, vs
	cmp	x1, x2
	mov	x1, #0
	csel	x18, x1, x2, eq
	mrs	x19, nzcv
	b	selected
selected:
	/* Keep CMP across independent updates, including a W write. */
	cmp	x2, x3
	add	x6, x6, #1
	sub	w7, w7, #1
	csel	x20, x2, x3, lt
	/* W writes alias X, and immediate CMP reads SP directly. */
	mov	x21, #1
	cmp	x21, #1
	add	w21, w21, #1
	csel	x22, x2, x3, eq
	mov	x23, sp
	mov	x24, #16
	mov	sp, x24
	cmp	sp, #16
	sub	sp, sp, #16
	csel	x24, x2, x3, eq
	mov	sp, x23
	cmp	x2, x3
	adds	x25, x21, #1
	csel	x26, x2, x3, lt
	/* Register CMP retains the old value even when Rd aliases Rn. */
	cmp	x21, x25
	add	x21, x21, #2
	csel	x27, x2, x3, lt
	cmp	x2, x3
	add	x6, x6, #1
	b.ge	failed
	b	conditional_compare
checked:
	mov	x0, #4
	adr	x1, message
	hlt	#0xf000
	adr	x1, success
	b	exit
failed:
	adr	x1, failure
exit:
	mov	x0, #0x18
	hlt	#0xf000
replacement:
	add	x11, x5, #2
.balign 8
success: .quad 0x20026, 0
failure: .quad 0x20026, 1
message: .asciz "State OK\n"

.balign 2048
vectors:
	.space	0x200
	mrs	x8, elr_el1
	mrs	x9, esr_el1
	tst	x9, #0xfc000000
	b.eq	2f
	tbz	x9, #31, 1f
2:
	add	x14, x8, #4
	msr	elr_el1, x14
1:
	eret

.balign 4096
patch:
	add	x11, x5, #1
	b	after

/* The branch on the next page cannot qualify the preceding TB. */
.org 8192 - 8
page_tail:
	add	x25, x2, #10
	add	x26, x25, #11
	b	wide


/* Keep the exception vectors and self-modifying code at fixed offsets. */
conditional_compare:
	mov	x0, #0
	mov	x1, #1
	mov	x2, #-1
	mov	x3, #0x80000000
	b	literals
literals:
	.irp	value, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
	cmp	x0, x1
	ccmp	w0, w1, #\value, hi
	mrs	x4, nzcv
	lsr	x4, x4, #28
	cmp	x4, #\value
	b.ne	failed
	cmp	w3, #1
	ccmn	x2, #1, #\value, ge
	mrs	x4, nzcv
	lsr	x4, x4, #28
	cmp	x4, #\value
	b.ne	failed
	.endr
	/* True comparisons must export arithmetic flags instead. */
	cmp	w3, w1
	ccmp	x0, #1, #0, lt
	mrs	x5, nzcv
	cmp	x1, #1
	ccmn	w2, w1, #0, eq
	mrs	x6, nzcv
	cmp	x0, x1
	ccmp	x1, x0, #0, al
	mrs	x7, nzcv
	cmp	x1, x2
	ccmn	w3, #1, #0, nv
	mrs	x8, nzcv
	cmp	x0, x1
	mov	x0, x1
	ccmp	x0, x1, #9, eq
	mrs	x9, nzcv
	mov	x20, #1
	mov	x21, #0x8000000080000000
	b	shift_compare
shift_compare:
	cmp	w20, w21, asr #31
	b.le	failed
	cmp	x20, x21, lsr #63
	b.ne	failed
	cmp	x20, x21, asr #63
	csel	x22, x20, x21, gt
	cmp	x21, x20, lsl #63
	b.ls	failed
	adds	w21, w20, w21, lsr #31
	subs	x20, x20, x21, lsl #1
	mrs	x23, nzcv
	mov	x15, sp
	mov	x16, #0x100000000
	mov	x17, #-1
	mov	sp, x16
	b	extended
extended:
	cmp	sp, w17, uxtw
	b.ls	failed
	cmp	wsp, w17, sxtb #4
	b.le	failed
	adds	x18, sp, x17, sxtx #4
	mrs	x19, nzcv
	subs	w17, wsp, w17, uxth
	mrs	x20, nzcv
	adds	x16, x16, xzr, uxtx
	mrs	x21, nzcv
	mov	sp, x15
	cmp	x16, x16
bad_shift:
	/* ADDS X0, X1, W2, SXTW with a reserved shift of five. */
	.inst	0xab22d420
	b.ne	failed
	adr	x12, bad_shift
	cmp	x8, x12
	b.ne	failed
	lsr	x9, x9, #26
	cbnz	x9, failed
	mov	x15, sp
	mov	x16, #-1
	mov	sp, x16
	b	imm_flags
imm_flags:
	adds	w17, wsp, #1
	b.cc	failed
	cbnz	x17, failed
	subs	x18, sp, #4095, lsl #12
	b.cc	failed
	mov	sp, x15
	adds	x16, x16, #1
	b.ne	failed
	subs	w16, w16, #4095
	b.cs	failed
	cmn	x16, #4095
	mrs	x19, nzcv
	mov	x0, #-1
	mov	x1, #1
	b	long_chain
long_chain:
	adcs	x12, x0, x1
	sbcs	x13, x1, x12
	adcs	w14, w12, w13
	sbcs	w15, w14, w13
	b	reset_carry
reset_carry:
	msr	nzcv, xzr
	b	carry_chain
carry_chain:
	adcs	w0, w0, w1
	sbcs	x1, xzr, x1
	mrs	x2, nzcv
	adcs	x1, x1, xzr
	b.cs	failed
	sbcs	w3, wzr, wzr
	mrs	x4, nzcv
	adcs	xzr, x1, x1
	svc	#42
	adc	x5, xzr, xzr
	cbz	x5, failed
	mov	w6, #-1
	mov	x7, #0x7fffffffffffffff
	mov	w8, #0x7fffffff
	cmp	x5, x5
	b	zero_branch
zero_branch:
	add	x9, x6, #1
	cbz	w9, 1f
	b	failed
1:
	sub	x9, x9, #1
	cbnz	x9, 2f
	b	failed
2:
	add	w10, w8, #1
	tbz	w10, #31, failed
	add	x11, x7, #1
	tbnz	x11, #63, 3f
	b	failed
3:
	add	x12, x7, #2
	nop
	add	x13, x12, #3
	cbz	x13, failed
	b.ne	failed
	b	direct_call
direct_call:
	add	x14, x13, #4
	bl	direct_target
direct_return:
	adr	x16, direct_return
	cmp	x30, x16
	b.ne	failed
	adr	x30, indirect_target
	b	indirect_call
indirect_call:
	add	x17, x30, #5
	blr	x30
indirect_return:
	adr	x16, indirect_return
	cmp	x30, x16
	b.ne	failed
	add	x19, x18, #7
	nop
	add	x20, x19, #8
	bl	fallback_target
	mov	x23, #0x100000000
	add	x23, x23, #1
	mov	x25, #1
	mov	x6, #-1
	b	result_branch
direct_target:
	add	x15, x30, #4
	ret
indirect_target:
	add	x18, x17, #6
	ret
fallback_target:
	ret

/* Keep the two result branches at known guest PCs for IR checks. */
.balign 4096
result_branch:
	subs	x23, x23, #1
	b.ne	1f
	b	failed
1:
	mrs	x20, nzcv
	adc	x21, xzr, xzr
	subs	x24, x25, #1
	b.eq	2f
	b	failed
2:
	mrs	x22, nzcv
	adc	x26, xzr, xzr
	/* The exception must preserve Z and the exact faulting PC. */
result_fault:
	ldr	x14, [x6]
	b.ne	failed
	adr	x15, result_fault
	cmp	x8, x15
	b.ne	failed
	/* A write between SUBS and the branch invalidates the result. */
	subs	x27, x25, #1
	add	x27, x27, #1
	b.ne	failed
	subs	w28, w25, #1
	b.ne	failed
	subs	x23, x23, #1
	b.eq	failed
	mrs	x19, nzcv
	/* INT64_MIN - 1 overflows with no borrow. Preserve SP. */
	mov	x16, sp
	mov	x17, #0x8000000000000000
	mov	sp, x17
	b	result_overflow
result_overflow:
	subs	x22, sp, #1
	b.eq	failed
	mov	sp, x16
	b.vc	failed
	b.cc	failed
	b.mi	failed
	/* Zero minus one borrows, and the result aliases the input. */
	mov	x23, #0
	b	result_borrow
result_borrow:
	subs	x23, x23, #1
	b.eq	failed
	b.cs	failed
	b.vs	failed
	b.pl	failed
	adc	x24, xzr, xzr
	cbnz	x24, failed
	mov	x22, #1
	b	split_result

/* Force a TB boundary between adjacent SUBS and B.NE. */
.org 16384 - 4
split_result:
	subs	x22, x22, #1
	b.ne	failed
	b.vs	failed
	adc	x24, xzr, xzr
	cbz	x24, failed
	adr	x25, words
	mov	x28, #2
	mov	w0, #0x41
	b	store_loop

/* Indexed wide character stores followed by a countdown. */
.balign 64
store_loop:
	str	w0, [x25, x28, lsl #2]
	subs	x28, x28, #1
	b.ne	store_loop
	mrs	x21, nzcv
	mov	x22, #0x60000000
	cmp	x21, x22
	b.ne	failed
	ldr	w22, [x25]
	cbnz	w22, failed
	ldp	w22, w23, [x25, #4]
	cmp	w22, w0
	b.ne	failed
	cmp	w23, w0
	b.ne	failed
	mov	x28, #3
	b	merge_literal

/* CCMP replaces the nonzero SUBS result's flags with Z=C=V=1. */
.balign 64
merge_literal:
	subs	x27, x28, #1
	ccmp	x28, #0, #7, eq
	b.ne	failed
	mrs	x21, nzcv
	mov	x22, #0x70000000
	cmp	x21, x22
	b.ne	failed
	mov	x28, #1
	b	merge_sum

/* CCMN computes 1 + 1, clearing the Z set by SUBS. */
.balign 64
merge_sum:
	subs	x27, x28, #1
	ccmn	x28, #1, #4, eq
	b.eq	failed
	mrs	x21, nzcv
	cbnz	x21, failed
	b	shift_reg_block

/* 64-bit variable shifts in a single LATA block, including shift > 63. */
.balign 64
shift_reg_block:
	mov	x20, #0x8000000000000001
	mov	x21, #4
	mov	x22, #68
	lslv	x23, x20, x21
	lsrv	x24, x20, x21
	asrv	x25, x20, x22
	rorv	x26, x20, x21
	b	shift_reg_check

shift_reg_check:
	mov	x27, #0x0000000000000010
	cmp	x23, x27
	b.ne	failed
	mov	x27, #0x0800000000000000
	cmp	x24, x27
	b.ne	failed
	mov	x27, #0xf800000000000000
	cmp	x25, x27
	b.ne	failed
	mov	x27, #0x1800000000000000
	cmp	x26, x27
	b.ne	failed
	b	shift_reg32_block

/* 32-bit variable shifts in a single LATA block, including shift > 31. */
.balign 64
shift_reg32_block:
	mov	w20, #0x80000001
	mov	w21, #4
	mov	w22, #36
	lslv	w23, w20, w21
	lsrv	w24, w20, w21
	asrv	w25, w20, w22
	b	shift_reg32_check

shift_reg32_check:
	mov	w27, #0x00000010
	cmp	x23, x27
	b.ne	failed
	mov	w27, #0x08000000
	cmp	x24, x27
	b.ne	failed
	mov	w27, #0xf8000000
	cmp	x25, x27
	b.ne	failed
	b	mul_block

/* 32-bit and 64-bit MUL in a single LATA block. */
.balign 64
mul_block:
	mov	x20, #0x1234
	mov	x21, #0x100000
	mul	w22, w20, w21
	mul	x23, x20, x21
	b	mul_check

mul_check:
	mov	w27, #0x234
	lsl	w27, w27, #20
	cmp	x22, x27
	b.ne	failed
	lsl	x27, x20, #20
	cmp	x23, x27
	b.ne	failed
	b	clz_block

/* 64-bit CLZ in a single LATA block. */
.balign 64
clz_block:
	mov	x20, #0x800
	mov	x21, #0
	clz	x22, x20
	clz	x23, x21
	b	clz_check

clz_check:
	cmp	x22, #52
	b.ne	failed
	cmp	x23, #64
	b.ne	failed
	b	rev_block

/* 64-bit REV in a single LATA block. */
.balign 64
rev_block:
	mov	x20, #0x1234
	rev	x21, x20
	b	rev_check

rev_check:
	mov	x27, #0x3412
	lsl	x27, x27, #48
	cmp	x21, x27
	b.ne	failed
	b	xzr_logic_block

/* XZR source in LATA logical block (MVN). */
.balign 64
xzr_logic_block:
	mov	x20, #0x55
	mvn	x21, x20
	b	xzr_logic_check

xzr_logic_check:
	mov	x27, #~0x55
	cmp	x21, x27
	b.ne	failed
	b	w_hils_block

/* W subtraction HI/LS and W CMP -> X CSEL with differing upper 32 bits. */
.balign 64
w_hils_block:
	mov	w20, #2
	mov	w21, #1
	cmp	w20, w21
	b.hi	1f
	b	failed
1:
	cmp	w20, w21
	b.ls	failed
	cmp	w21, w20
	b.hi	failed
	cmp	w21, w20
	b.ls	2f
	b	failed
2:
	mov	x22, #1
	lsl	x22, x22, #32
	add	x22, x22, #5
	mov	x23, #5
	cmp	w22, w23
	csel	x24, x22, x23, eq
	cmp	x24, x22
	b.ne	failed
	b	br_exit_block

/* LATA integer block ending with BR. */
.balign 64
br_exit_block:
	adr	x20, br_exit_target
	mov	x21, #3
	add	x21, x21, #4
	br	x20

br_exit_target:
	cmp	x21, #7
	b.ne	failed
	adr	x20, br_exit_hit_target
	mov	x21, #3
	b	br_exit_hit

/* Pure LATA integer block ending with BR. */
.balign 64
br_exit_hit:
	add	x21, x21, #0x123
	br	x20

br_exit_hit_target:
	cmp	x21, #0x126
	b.ne	failed
	mov	x20, #0
	mov	x21, #1
	mov	x22, #5
	b	result_mipl_block

/* RESULT_BRANCH MI/PL: negative, zero, positive, and fallback with gap. */
.balign 64
result_mipl_block:
	subs	x23, x20, #1
	b.mi	1f
	b	failed
1:
	subs	x24, x21, #1
	b.pl	2f
	b	failed
2:
	subs	x25, x22, #1
	b.pl	3f
	b	failed
3:
	subs	x26, x20, #1
	add	x27, x21, #1
	b.mi	4f
	b	failed
4:
	b	checked

.data
data:	.quad 0
words:	.word 0, 0, 0
