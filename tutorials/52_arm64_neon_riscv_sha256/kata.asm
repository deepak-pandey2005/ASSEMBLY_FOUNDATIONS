; Kata (52_arm64_neon_riscv_sha256): Practice kata for 52_arm64_neon_riscv_sha256: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
