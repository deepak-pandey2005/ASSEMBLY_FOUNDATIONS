; Kata Solution (31_multithreading_raw_clone): Practice kata for 31_multithreading_raw_clone: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
