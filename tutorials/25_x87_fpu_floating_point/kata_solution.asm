; Kata Solution (25_x87_fpu_floating_point): Practice kata for 25_x87_fpu_floating_point: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
