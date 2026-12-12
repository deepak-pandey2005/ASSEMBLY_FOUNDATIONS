; Kata Solution (26_terminal_graphics_and_raw_io): Practice kata for 26_terminal_graphics_and_raw_io: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
