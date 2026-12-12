; Kata Solution (10_process_and_ipc): Practice kata for 10_process_and_ipc: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
