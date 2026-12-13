/* SPDX-License-Identifier: GPL-2.0-only */
.global _start
_start:
	/* PSCI CPU_ON, affinity 1, context ID 0. */
	mov	x0, #0xc4000000
	add	x0, x0, #3
	mov	x1, #1
	adr	x2, reader
	mov	x3, #0
	hvc	#0
	cbnz	x0, failed
	adr	x4, result
	adr	x5, patch
	mov	w6, #1
wait_result:
	yield
	ldar	w7, [x4]
	cbz	w7, wait_result
	cmp	w7, w6
	b.ne	failed
	cmp	w6, #64
	b.eq	done
	add	w6, w6, #1
	/* Publish ADD X11, X10, #round before releasing the reader. */
	ldr	w8, template
	orr	w8, w8, w6, lsl #10
	str	w8, [x5]
	dc	cvau, x5
	dsb	ish
	ic	ivau, x5
	dsb	ish
	stlr	wzr, [x4]
	b	wait_result

reader:
	mrs	x9, mpidr_el1
	and	x9, x9, #0xff
	cmp	x9, #1
	b.ne	failed
	adr	x4, result
	mov	x10, #0
wait_patch:
	yield
	ldar	w7, [x4]
	cbnz	w7, wait_patch
	isb
	b	patch
report:
	tst	w11, #0x7f
	b.eq	failed
	stlr	w11, [x4]
	b	wait_patch

done:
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
template:
	add	x11, x10, #0
.balign 8
success: .quad 0x20026, 0
failure: .quad 0x20026, 1
message: .asciz "SMP OK\n"

.balign 4096
patch:
	add	x11, x10, #1
	and	w11, w11, #0xfff
	ands	x11, x11, x11
	b.ne	report
	b	failed

.data
result: .word 0
