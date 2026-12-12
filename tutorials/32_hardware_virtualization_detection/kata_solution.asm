; Kata Solution (32_hardware_virtualization_detection): Practice kata for 32_hardware_virtualization_detection: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
