/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
 * VPGATHERDD / VPGATHERDQ regression test (VEX.128 and VEX.256 forms).
 *
 * Covers: 32-bit VSIB indices in XMM and YMM registers, sign extension of
 * negative indices, the scale factor, base+displacement, the base-less disp32
 * form, partially masked gathers where the disabled elements must not be
 * accessed, the VEX.128 upper-half clearing, the #UD raised when destination,
 * mask and index registers overlap, and the architected partial state left
 * behind when an active element takes a page fault.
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
    idt_gate 14, pf
    lidt idtr(%rip)

    /* An unexpected #UD outside the overlap cases reports the current step. */
    lea fail(%rip), %r12

    /* Common operands: rdi points at buf, all-ones mask, init vectors. */
    lea buf(%rip), %rdi
    vmovdqu ones(%rip), %xmm3
    vmovdqu init_dst(%rip), %ymm1

    mark 1
    /* VPGATHERDD xmm: positive indices, scale 4. */
    vmovdqu idx_dd(%rip), %xmm2
    vmovdqu init_dst(%rip), %ymm1
    vmovdqu ones(%rip), %xmm3
    vpgatherdd %xmm3, (%rdi,%xmm2,4), %xmm1
    vmovdqu %ymm1, result(%rip)
    vmovdqu %ymm3, result+32(%rip)
    expect64 result(%rip), 0x0000010200000101
    expect64 result+8(%rip), 0x0000010400000103
    expect64 result+16(%rip), 0
    expect64 result+24(%rip), 0
    expect64 result+32(%rip), 0
    expect64 result+40(%rip), 0

    mark 2
    /* VPGATHERDD xmm: negative dword indices must be sign extended. */
    lea buf+32(%rip), %rdi
    vmovdqu idx_neg(%rip), %xmm2
    vmovdqu init_dst(%rip), %ymm1
    vmovdqu ones(%rip), %xmm3
    vpgatherdd %xmm3, (%rdi,%xmm2,4), %xmm1
    vmovdqu %ymm1, result(%rip)
    expect64 result(%rip), 0x0000010300000101
    expect64 result+8(%rip), 0x0000010700000105
    lea buf(%rip), %rdi

    mark 3
    /* Disabled elements keep the destination and are never accessed. */
    vmovdqu idx_garbage(%rip), %xmm2
    vmovdqu half_mask(%rip), %xmm3
    vmovdqu init_dst(%rip), %ymm1
    vpgatherdd %xmm3, (%rdi,%xmm2,4), %xmm1
    vmovdqu %ymm1, result(%rip)
    vmovdqu %ymm3, result+32(%rip)
    expect64 result(%rip), 0xdeadbeef00000101
    expect64 result+8(%rip), 0xdeadbeef00000103
    expect64 result+32(%rip), 0
    expect64 result+40(%rip), 0

    mark 4
    /* VPGATHERDD ymm: eight dword indices from a ymm VSIB operand. */
    vmovdqu idx_dd8(%rip), %ymm2
    vmovdqu ones(%rip), %ymm3
    vmovdqu init_dst(%rip), %ymm1
    vpgatherdd %ymm3, (%rdi,%ymm2,4), %ymm1
    vmovdqu %ymm1, result(%rip)
    vmovdqu %ymm3, result+32(%rip)
    expect64 result(%rip), 0x0000010200000101
    expect64 result+8(%rip), 0x0000010400000103
    expect64 result+16(%rip), 0x0000010600000105
    expect64 result+24(%rip), 0x0000010800000107
    expect64 result+32(%rip), 0
    expect64 result+40(%rip), 0

    mark 5
    /* VPGATHERDQ xmm: two qwords addressed by two dword indices. */
    vmovdqu idx_dq(%rip), %xmm2
    vmovdqu ones(%rip), %xmm3
    vmovdqu init_dst(%rip), %ymm1
    vpgatherdq %xmm3, (%rdi,%xmm2,4), %xmm1
    vmovdqu %ymm1, result(%rip)
    expect64 result(%rip), 0x0000010200000101
    expect64 result+8(%rip), 0x0000010400000103
    expect64 result+16(%rip), 0

    mark 6
    /* VPGATHERDQ ymm: four qwords, upper indices come from dword lanes 2-3. */
    vmovdqu idx_dq4(%rip), %xmm2
    vmovdqu ones(%rip), %ymm3
    vmovdqu init_dst(%rip), %ymm1
    vpgatherdq %ymm3, (%rdi,%xmm2,4), %ymm1
    vmovdqu %ymm1, result(%rip)
    expect64 result(%rip), 0x0000010200000101
    expect64 result+8(%rip), 0x0000010300000102
    expect64 result+16(%rip), 0x0000010400000103
    expect64 result+24(%rip), 0x0000010500000104

    mark 7
    /* Base-less VSIB operand: disp32 + index*scale. */
    vmovdqu idx_dd(%rip), %xmm2
    vmovdqu ones(%rip), %xmm3
    vmovdqu init_dst(%rip), %ymm1
    vpgatherdd %xmm3, buf(,%xmm2,4), %xmm1
    vmovdqu %ymm1, result(%rip)
    expect64 result(%rip), 0x0000010200000101
    expect64 result+8(%rip), 0x0000010400000103

    mark 8
    /* Overlapping destination/mask/index registers raise #UD. */
    lea ud1(%rip), %r12
    xor %r15d, %r15d
    vmovdqu ones(%rip), %xmm1
    vpgatherdd %xmm1, (%rdi,%xmm2,4), %xmm1
ud1:
    cmp $6, %r15d
    jne fail
    lea ud2(%rip), %r12
    xor %r15d, %r15d
    vmovdqu ones(%rip), %xmm1
    vpgatherdd %xmm3, (%rdi,%xmm1,4), %xmm1
ud2:
    cmp $6, %r15d
    jne fail
    lea ud3(%rip), %r12
    xor %r15d, %r15d
    vmovdqu ones(%rip), %xmm2
    vpgatherdd %xmm2, (%rdi,%xmm2,4), %xmm1
ud3:
    cmp $6, %r15d
    jne fail

    mark 9
    /* A faulting active element leaves the completed elements and mask
     * behind; the retry after the page is restored completes the gather. */
    movl $0xaaaabbbb, 0x3ff000
    movl $0xccccdddd, 0x400000
    movl $0xeeeeffff, 0x401000
    movl $0x12345678, 0x402000
    mov %cr3, %rax
    mov (%rax), %rcx
    and $-4096, %rcx
    mov (%rcx), %rcx
    and $-4096, %rcx
    mov 16(%rcx), %rax
    mov %rax, saved_pde(%rip)
    movq $0, 16(%rcx)
    mov %cr3, %rax
    mov %rax, %cr3
    mov $0x3ff000, %edi
    vmovdqu idx_fault(%rip), %xmm2
    vmovdqu ones(%rip), %xmm3
    vmovdqu init_dst(%rip), %ymm1
    xor %r15d, %r15d
    vpgatherdd %xmm3, (%rdi,%xmm2,4), %xmm1
    cmp $1, %r15d
    jne fail
    expect64 fault_addr(%rip), 0x400000
    vmovdqu partial_dst(%rip), %ymm4
    vmovdqu partial_mask(%rip), %ymm5
    vmovdqu %ymm4, result(%rip)
    vmovdqu %ymm5, result+32(%rip)
    vmovdqu %ymm1, result+64(%rip)
    vmovdqu %ymm3, result+96(%rip)
    expect64 result(%rip), 0xdeadbeefaaaabbbb
    expect64 result+8(%rip), 0xdeadbeefcafef00d
    expect64 result+16(%rip), 0xdeadbeefcafef00d
    expect64 result+24(%rip), 0xdeadbeefcafef00d
    expect64 result+32(%rip), 0xffffffff00000000
    expect64 result+40(%rip), 0xffffffffffffffff
    expect64 result+64(%rip), 0xccccddddaaaabbbb
    expect64 result+72(%rip), 0x12345678eeeeffff
    expect64 result+80(%rip), 0
    expect64 result+88(%rip), 0
    expect64 result+96(%rip), 0
    expect64 result+104(%rip), 0

    mark 10
    /* A 256-bit gather faulting in its upper half preserves the low half
     * results, the untouched high half elements and the pending mask. */
    movl $0xaaaab000, 0x3ff000
    movl $0xaaaab001, 0x3ff004
    movl $0xaaaab002, 0x3ff008
    movl $0xaaaab003, 0x3ff00c
    movl $0xccccd000, 0x400000
    movl $0xccccd001, 0x401000
    movl $0xccccd002, 0x402000
    movl $0xccccd003, 0x403000
    mov %cr3, %rax
    mov (%rax), %rcx
    and $-4096, %rcx
    mov (%rcx), %rcx
    and $-4096, %rcx
    mov 16(%rcx), %rax
    mov %rax, saved_pde(%rip)
    movq $0, 16(%rcx)
    mov %cr3, %rax
    mov %rax, %cr3
    mov $0x3ff000, %edi
    vmovdqu idx_fault8(%rip), %ymm2
    vmovdqu ones(%rip), %ymm3
    vmovdqu init_dst(%rip), %ymm1
    xor %r15d, %r15d
    vpgatherdd %ymm3, (%rdi,%ymm2,4), %ymm1
    cmp $1, %r15d
    jne fail
    expect64 fault_addr(%rip), 0x400000
    vmovdqu partial_dst(%rip), %ymm4
    vmovdqu partial_mask(%rip), %ymm5
    vmovdqu %ymm4, result(%rip)
    vmovdqu %ymm5, result+32(%rip)
    vmovdqu %ymm1, result+64(%rip)
    vmovdqu %ymm3, result+96(%rip)
    expect64 result(%rip), 0xaaaab001aaaab000
    expect64 result+8(%rip), 0xaaaab003aaaab002
    expect64 result+16(%rip), 0xdeadbeefcafef00d
    expect64 result+24(%rip), 0xdeadbeefcafef00d
    expect64 result+32(%rip), 0
    expect64 result+40(%rip), 0
    expect64 result+48(%rip), 0xffffffffffffffff
    expect64 result+56(%rip), 0xffffffffffffffff
    expect64 result+64(%rip), 0xaaaab001aaaab000
    expect64 result+72(%rip), 0xaaaab003aaaab002
    expect64 result+80(%rip), 0xccccd001ccccd000
    expect64 result+88(%rip), 0xccccd003ccccd002
    expect64 result+96(%rip), 0
    expect64 result+104(%rip), 0

    mov $0x10, %eax
    out %eax, $0xf4
    hlt
fail:
    movzbl step(%rip), %eax
    out %al, $0xe9
    mov $0x11, %eax
    out %eax, $0xf4
    hlt
ud:
    mov $6, %r15d
    mov %r12, (%rsp)
    iretq
gp:
    mov $13, %r15d
    jmp fail
pf:
    mov %cr2, %rax
    mov %rax, fault_addr(%rip)
    vmovdqu %ymm1, partial_dst(%rip)
    vmovdqu %ymm3, partial_mask(%rip)
    inc %r15d
    mov %cr3, %rax
    mov (%rax), %rcx
    and $-4096, %rcx
    mov (%rcx), %rcx
    and $-4096, %rcx
    mov saved_pde(%rip), %rdx
    mov %rdx, 16(%rcx)
    mov %cr3, %rax
    mov %rax, %cr3
    add $8, %rsp
    iretq

.data
.balign 64
buf:  .long 0x101, 0x102, 0x103, 0x104, 0x105, 0x106, 0x107, 0x108
      .long 0x109, 0x10a, 0x10b, 0x10c, 0x10d, 0x10e, 0x10f, 0x110
      .long 0x111, 0x112, 0x113, 0x114, 0x115, 0x116, 0x117, 0x118
.balign 32
init_dst:  .quad 0xdeadbeefcafef00d, 0xdeadbeefcafef00d
           .quad 0xdeadbeefcafef00d, 0xdeadbeefcafef00d
ones:      .long 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff
           .long 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff
idx_dd:    .long 0, 1, 2, 3
idx_neg:   .long -8, -6, -4, -2
idx_garbage: .long 0, 0x7ffffff0, 2, 0x7ffffff8
half_mask: .long 0x80000000, 0, 0x80000000, 0
idx_dd8:   .long 0, 1, 2, 3, 4, 5, 6, 7
idx_dq:    .long 0, 2
idx_dq4:   .long 0, 1, 2, 3
idx_fault: .long 0, 1024, 2048, 3072
idx_fault8: .long 0, 1, 2, 3, 1024, 2048, 3072, 4096
saved_pde: .quad 0
fault_addr: .quad 0
partial_dst:  .quad 0, 0, 0, 0
partial_mask: .quad 0, 0, 0, 0
result:    .space 160
step:      .byte 0
idtr:      .short 20*16-1
           .quad idt
.balign 16
idt:       .space 20*16
