# GAS (AT&T Syntax) Equivalent for Module 08: Debugging with GDB
.section .text
.global _start
_start:
    movq $0x2A, %rax
    movq %rax, %rdi
    movl $60, %eax
    syscall
