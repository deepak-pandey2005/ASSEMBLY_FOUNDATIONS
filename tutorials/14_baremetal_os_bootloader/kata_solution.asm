; Kata Solution (14_baremetal_os_bootloader): Practice kata for 14_baremetal_os_bootloader: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
