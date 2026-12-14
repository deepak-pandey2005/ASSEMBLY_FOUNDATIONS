; Standardized Unoptimized Variant (44_baremetal_long_mode_paging)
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
