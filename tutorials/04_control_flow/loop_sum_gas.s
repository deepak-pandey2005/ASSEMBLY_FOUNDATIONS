# GAS (AT&T Syntax) Equivalent for Module 04: Control Flow
.section .text
.global _start
_start:
    xorl %eax, %eax
    movl $9, %ecx
1:
    addl %ecx, %eax
    decl %ecx
    jnz 1b
    subl $3, %eax
    movl %eax, %edi
    movl $60, %eax
    syscall
