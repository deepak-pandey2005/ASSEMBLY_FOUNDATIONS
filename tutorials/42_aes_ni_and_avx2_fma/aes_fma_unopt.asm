; ==============================================================================
; tutorials/42_aes_ni_and_avx2_fma/aes_fma_unopt.asm
; Unoptimized baseline: scalar float MAC loop + scalar XOR cipher round
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 32
    vec_a: dd 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0
    vec_b: dd 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0
    vec_c: dd 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5
    msg_ok: db "[+] [UNOPT] Scalar float MAC + cipher baseline complete.", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 32
    out_v: resd 8

section .text
global _start
_start:
    lea rsi, [rel vec_a]
    lea rdx, [rel vec_b]
    lea rbx, [rel vec_c]
    lea rdi, [rel out_v]
    xor ecx, ecx
.loop:
    movss xmm0, [rsi + rcx*4]
    mulss xmm0, [rdx + rcx*4]
    addss xmm0, [rbx + rcx*4]
    movss [rdi + rcx*4], xmm0
    inc ecx
    cmp ecx, 8
    jl .loop

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
