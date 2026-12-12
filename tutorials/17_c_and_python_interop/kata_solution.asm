; Kata Solution (17_c_and_python_interop): Practice kata for 17_c_and_python_interop: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
