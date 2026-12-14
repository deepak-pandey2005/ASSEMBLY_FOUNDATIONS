# GAS (AT&T Syntax) Equivalent for Module 06: System Calls
.section .data
msg: .ascii "[GAS] Syscall write OK\n"
len = . - msg
.section .text
.global _start
_start:
    movl $1, %eax
    movl $1, %edi
    leaq msg(%rip), %rsi
    movl $len, %edx
    syscall
    movl $60, %eax
    xorl %edi, %edi
    syscall
