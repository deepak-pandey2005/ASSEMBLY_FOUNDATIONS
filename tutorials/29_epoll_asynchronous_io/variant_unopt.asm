; Standardized Unoptimized Variant (29_epoll_asynchronous_io)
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
