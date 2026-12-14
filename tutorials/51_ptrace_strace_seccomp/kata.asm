; Kata (51_ptrace_strace_seccomp): Practice kata for 51_ptrace_strace_seccomp: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
