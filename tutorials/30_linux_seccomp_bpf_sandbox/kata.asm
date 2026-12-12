; Kata (30_linux_seccomp_bpf_sandbox): Practice kata for 30_linux_seccomp_bpf_sandbox: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
