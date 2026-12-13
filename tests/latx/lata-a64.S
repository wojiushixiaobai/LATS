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
	b	wide

/* These two-instruction blocks must stay on the generic path. */
wide:
	add	x15, x2, #2048
	b	narrow
narrow:
	add	w16, w2, #1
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
	cmp	x5, #1
	b.ne	failed
	mov	x14, #0x60000000
	cmp	x6, x14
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

.data
data:	.quad 0
