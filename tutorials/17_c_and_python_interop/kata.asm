; Kata (17_c_and_python_interop): Practice kata for 17_c_and_python_interop: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
