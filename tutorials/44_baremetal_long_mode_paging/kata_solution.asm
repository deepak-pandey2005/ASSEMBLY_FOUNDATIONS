; Kata Solution (44_baremetal_long_mode_paging): Practice kata for 44_baremetal_long_mode_paging: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
