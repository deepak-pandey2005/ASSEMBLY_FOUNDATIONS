; Standardized Unoptimized Variant (22_binary_security_foundations)
%include "../../lib/io.inc"
section .text
global _start
_start:
    mov rax, 0
    mov rcx, 100000
.lp: add rax, rcx
    dec rcx
    jnz .lp
    EXIT_CODE 0
