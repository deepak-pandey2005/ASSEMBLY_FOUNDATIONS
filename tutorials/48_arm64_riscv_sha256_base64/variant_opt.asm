; Standardized Optimized Variant (48_arm64_riscv_sha256_base64) — O(1) closed-form + 32-bit zero-ext
%include "../../lib/io.inc"
section .text
global _start
_start:
    mov eax, 100000
    lea rcx, [rax + 1]
    imul rax, rcx
    shr rax, 1
    EXIT_CODE 0
