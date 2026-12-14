# GAS (AT&T Syntax) Equivalent for Module 07: Strings & Arrays
.section .data
s: .asciz "Assembly"
.section .text
.global _start
_start:
    leaq s(%rip), %rdi
    xorl %eax, %eax
1:
    cmpb $0, (%rdi,%rax,1)
    je 2f
    incl %eax
    jmp 1b
2:
    movl %eax, %edi
    movl $60, %eax
    syscall
