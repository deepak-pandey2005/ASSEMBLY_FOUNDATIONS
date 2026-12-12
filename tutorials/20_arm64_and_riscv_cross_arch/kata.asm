; Kata (20_arm64_and_riscv_cross_arch): Practice kata for 20_arm64_and_riscv_cross_arch: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
