; Kata (49_kernel64_shell_scheduler): Practice kata for 49_kernel64_shell_scheduler: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
