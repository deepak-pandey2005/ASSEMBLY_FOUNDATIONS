; Kata (45_ebpf_and_seccomp_bpf): Practice kata for 45_ebpf_and_seccomp_bpf: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
