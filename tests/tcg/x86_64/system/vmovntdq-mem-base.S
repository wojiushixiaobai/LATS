/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
 * VEX VMOVNTDQ regression test.
 *
 * The instruction is a store-only form, so every case stores with VMOVNTDQ
 * and verifies the result with ordinary loads.  Cases cover a bare base
 * register, a displacement, a base register plus index, a RIP-relative
 * operand, and the #GP(0) generated for a misaligned destination, which must
 * not have written anything.
 */

.text
.globl main

.macro idt_gate n, handler
    lea idt+16*\n(%rip), %rdi
    lea \handler(%rip), %rax
    mov %ax, 0(%rdi)
    movw $8, 2(%rdi)
    movw $0x8e00, 4(%rdi)
    shr $16, %rax
    mov %ax, 6(%rdi)
    shr $16, %rax
    mov %eax, 8(%rdi)
.endm

.macro mark n
    movb $\n, step(%rip)
.endm

.macro expect64 addr, value
    movabs $\value, %rax
    cmpq %rax, \addr
    jne fail
.endm

main:
    mov %cr4, %rax
    or $0x40600, %rax
    mov %rax, %cr4
    xor %ecx, %ecx
    xor %edx, %edx
    mov $7, %eax
    xsetbv

    idt_gate 6, ud
    idt_gate 13, gp
    lidt idtr(%rip)

    /* Clear the destination buffer and buf_rip. */
    xor %eax, %eax
    lea buf(%rip), %r9
    mov $16, %ecx
1:  movq %rax, (%r9)
    add $8, %r9
    dec %ecx
    jnz 1b
    lea buf_rip(%rip), %r9
    mov $4, %ecx
2:  movq %rax, (%r9)
    add $8, %r9
    dec %ecx
    jnz 2b
    lea buf(%rip), %r9

    mark 1
    /* VEX.128 store to [base]. */
    vmovdqu src128(%rip), %xmm0
    vmovntdq %xmm0, (%r9)
    expect64 (%r9), 0x0102030405060708
    expect64 buf+8(%rip), 0x1112131415161718
    expect64 buf+16(%rip), 0

    mark 2
    /* VEX.128 store to [base + disp]. */
    vmovntdq %xmm0, 16(%r9)
    expect64 buf+16(%rip), 0x0102030405060708
    expect64 buf+24(%rip), 0x1112131415161718

    mark 3
    /* VEX.256 store to [base]. */
    vmovdqu src256(%rip), %ymm0
    vmovntdq %ymm0, 32(%r9)
    expect64 buf+32(%rip), 0x0102030405060708
    expect64 buf+40(%rip), 0x1112131415161718
    expect64 buf+48(%rip), 0x2122232425262728
    expect64 buf+56(%rip), 0x3132333435363738

    mark 4
    /* VEX.256 store to [base + index]. */
    mov $64, %rax
    vmovntdq %ymm0, (%r9,%rax,1)
    expect64 buf+64(%rip), 0x0102030405060708
    expect64 buf+88(%rip), 0x3132333435363738

    mark 5
    /* VEX.128 store with a RIP-relative operand. */
    vmovntdq %xmm0, buf_rip(%rip)
    expect64 buf_rip(%rip), 0x0102030405060708
    expect64 buf_rip+8(%rip), 0x1112131415161718

    mark 6
    /* A misaligned VEX.256 destination raises #GP(0) without writing. */
    lea gp_return(%rip), %r12
    xor %r15d, %r15d
    vmovntdq %ymm0, 16(%r9)
gp_return:
    cmp $13, %r15d
    jne fail
    expect64 buf+16(%rip), 0x0102030405060708
    expect64 buf+24(%rip), 0x1112131415161718

    mark 7
    /* A misaligned VEX.128 destination raises #GP(0) as well. */
    lea gp_return2(%rip), %r12
    xor %r15d, %r15d
    vmovntdq %xmm0, 8(%r9)
gp_return2:
    cmp $13, %r15d
    jne fail
    expect64 buf+8(%rip), 0x1112131415161718

    mov $0x10, %eax
    out %eax, $0xf4
    hlt
fail:
    movzbl step(%rip), %eax
    out %al, $0xe9
    mov $0x11, %eax
    out %eax, $0xf4
    hlt
gp:
    mov $13, %r15d
    add $8, %rsp
    mov %r12, (%rsp)
    iretq
ud:
    jmp fail

.data
.balign 64
buf:     .space 128
.balign 32
src128:  .quad 0x0102030405060708, 0x1112131415161718
src256:  .quad 0x0102030405060708, 0x1112131415161718
         .quad 0x2122232425262728, 0x3132333435363738
.balign 16
buf_rip: .space 32
step:    .byte 0
idtr:    .short 20*16-1
         .quad idt
.balign 16
idt:     .space 20*16
