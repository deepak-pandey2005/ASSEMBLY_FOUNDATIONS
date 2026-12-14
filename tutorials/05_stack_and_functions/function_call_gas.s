# GAS (AT&T Syntax) Equivalent for Module 05: Stack & Functions (SysV ABI)
.section .text
.global _start
add2:
    leal (%rdi,%rsi,1), %eax
    ret
_start:
    movl $20, %edi
    movl $22, %esi
    call add2
    movl %eax, %edi
    movl $60, %eax
    syscall
