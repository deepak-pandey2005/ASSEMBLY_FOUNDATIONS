# GAS (AT&T Syntax) Equivalent for Module 02: Registers & Addressing
.section .data
arr: .quad 10, 20, 30, 42
.section .text
.global _start
_start:
    leaq arr(%rip), %rbx
    movq $3, %rcx
    movq (%rbx,%rcx,8), %rdi            # SIB: base + index*scale
    movq $60, %rax
    syscall
