; Kata (31_multithreading_raw_clone): Practice kata for 31_multithreading_raw_clone: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
