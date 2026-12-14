; Kata (48_arm64_riscv_sha256_base64): Practice kata for 48_arm64_riscv_sha256_base64: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
