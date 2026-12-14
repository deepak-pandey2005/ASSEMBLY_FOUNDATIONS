; Kata Solution (51_ptrace_strace_seccomp): Practice kata for 51_ptrace_strace_seccomp: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
