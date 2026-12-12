; Kata (35_linux_futex_low_latency_mutex): Practice kata for 35_linux_futex_low_latency_mutex: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
