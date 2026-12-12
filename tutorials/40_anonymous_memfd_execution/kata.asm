; Kata (40_anonymous_memfd_execution): Practice kata for 40_anonymous_memfd_execution: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
