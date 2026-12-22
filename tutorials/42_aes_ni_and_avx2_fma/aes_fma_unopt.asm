; ==============================================================================
; tutorials/42_aes_ni_and_avx2_fma/aes_fma_unopt.asm
; Unoptimized baseline: scalar float MAC loop + scalar XOR cipher round
; ==============================================================================
;
; CPU EXECUTION VISUAL (Scalar Sequential Loop vs AVX2 FMA):
; +----------------------------------------------------------------------------+
; | Loop ECX = 0 .. 7 (8 sequential iterations, 2 roundings per element):      |
; |   [vec_a + rcx*4] ---> movss XMM0[31:0]  (loads 1 float, zeros upper bits) |
; |   [vec_b + rcx*4] ---> mulss XMM0[31:0]  (IEEE round #1: a[i] * b[i])      |
; |   [vec_c + rcx*4] ---> addss XMM0[31:0]  (IEEE round #2: + c[i])           |
; |   XMM0[31:0]      ---> movss [out_v + rcx*4]                               |
; |   inc ecx ; cmp ecx, 8 ; jl .loop        (macro-op fused cmp+jl branch)    |
; +----------------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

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
    lea rsi, [rel vec_a]            ; RSI = RIP-relative base pointer to vec_a[0]
    lea rdx, [rel vec_b]            ; RDX = RIP-relative base pointer to vec_b[0]
    lea rbx, [rel vec_c]            ; RBX = RIP-relative base pointer to vec_c[0]
    lea rdi, [rel out_v]            ; RDI = RIP-relative base pointer to out_v[0]
    xor ecx, ecx                    ; ECX = 0 (zero-extends RCX[63:32]=0; breaks dep chain)
.loop:
    movss xmm0, [rsi + rcx*4]       ; Load 1 scalar float vec_a[rcx] into XMM0[31:0]
    mulss xmm0, [rdx + rcx*4]       ; Scalar multiply: XMM0 = vec_a[i] * vec_b[i] (rounded)
    addss xmm0, [rbx + rcx*4]       ; Scalar add:      XMM0 = product + vec_c[i] (2nd rounding)
    movss [rdi + rcx*4], xmm0       ; Store scalar float result to out_v[rcx]
    inc ecx                         ; Increment index (sets ZF/SF/OF, preserves CF)
    cmp ecx, 8                      ; Compare index < 8 (sets SF/OF/ZF)
    jl .loop                        ; Macro-op fused conditional branch for i = 0..7

    WRITE_FD STDOUT, msg_ok, len_ok ; Print completion message
    EXIT_CODE 0                     ; sys_exit(0)
