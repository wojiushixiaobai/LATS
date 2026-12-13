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
