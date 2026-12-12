; Kata (28_kernel_timers_and_nanosleep): Practice kata for 28_kernel_timers_and_nanosleep: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
