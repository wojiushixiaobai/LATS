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

.data
data:	.quad 0
