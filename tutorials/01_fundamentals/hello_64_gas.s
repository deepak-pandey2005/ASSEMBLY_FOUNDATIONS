# GAS (AT&T Syntax) Equivalent for Module 01: Fundamentals
.section .data
msg: .ascii "[GAS] Hello x86-64!\n"
len = . - msg
.section .text
.global _start
_start:
    movq $1, %rax
    movq $1, %rdi
    leaq msg(%rip), %rsi
    movq $len, %rdx
    syscall
    movq $60, %rax
    xorq %rdi, %rdi
    syscall
