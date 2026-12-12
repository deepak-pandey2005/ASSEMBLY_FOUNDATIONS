; Kata (08_debugging_with_gdb): Practice kata for 08_debugging_with_gdb: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
