; Kata Solution (12_framebuffer_and_graphics): Practice kata for 12_framebuffer_and_graphics: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
