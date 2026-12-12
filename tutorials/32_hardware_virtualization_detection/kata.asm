; Kata (32_hardware_virtualization_detection): Practice kata for 32_hardware_virtualization_detection: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
