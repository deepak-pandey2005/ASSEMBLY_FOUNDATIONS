# GAS (AT&T Syntax) Equivalent for Module 03: Arithmetic & Logic
.section .text
.global _start
_start:
    movl $15, %eax
    imull $3, %eax
    subl $3, %eax
    movl %eax, %edi
    movl $60, %eax
    syscall
