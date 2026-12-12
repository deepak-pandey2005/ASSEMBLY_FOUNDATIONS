; Kata (37_kernel_hardware_performance_counters): Practice kata for 37_kernel_hardware_performance_counters: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
