; Kata Solution (24_linux_signals_and_exceptions): Practice kata for 24_linux_signals_and_exceptions: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
