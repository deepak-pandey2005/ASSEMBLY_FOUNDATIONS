; Kata Solution (48_arm64_riscv_sha256_base64): Practice kata for 48_arm64_riscv_sha256_base64: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
