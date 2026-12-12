; Kata (01_fundamentals): Exit with status 42 using sys_exit (60)
section .text
global _start
_start:
    mov eax, 60
    ; TODO: set rdi = 42
    syscall
