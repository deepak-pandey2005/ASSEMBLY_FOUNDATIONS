; ==============================================================================
; tutorials/25_x87_fpu_floating_point/fpu_math_opt.asm
; Optimized AVX2 Vector Float Math (vsqrtps + vfmadd231ps vs legacy x87 stack)
; ==============================================================================
;
; CPU EXECUTION VISUAL (AVX 256-bit 8-Lane IEEE-754 Float SQRT & Mask Verify):
; ------------------------------------------------------------------------------
;   Replaces scalar x87 stack (1 sqrt at a time) with 8 parallel IEEE-754 lanes:
;
;   [vals] (32B aligned):  | 81.0 | 64.0 | 49.0 | 36.0 | 25.0 | 16.0 |  9.0 |  4.0 |
;                             |      |      |      |      |      |      |      |
;   [ vmovaps ymm0,[vals] ]   v      v      v      v      v      v      v      v
;   [ vsqrtps ymm0, ymm0  ]  8 parallel hardware IEEE-754 single-precision sqrts
;                             |      |      |      |      |      |      |      |
;   YMM0 (computed):       |  9.0 |  8.0 |  7.0 |  6.0 |  5.0 |  4.0 |  3.0 |  2.0 |
;                             ==     ==     ==     ==     ==     ==     ==     ==
;   [ vcmpeqps ymm1,ymm0,[exp_v] ] -> Each lane = 0xFFFFFFFF (true) or 0x00000000
;                             |
;   [ vmovmskps eax, ymm1 ] --+--> Extracts MSB (sign bit) of all 8 lanes into EAX
;                                  EAX = 0b11111111 = 0xFF (all 8 lanes matched!)
;   [ vzeroupper ] -> [ cmp eax, 0xFF / jne .fail ] -> WRITE_FD -> EXIT_CODE 0
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 32                            ; 32-byte alignment required for vmovaps / memory operand
    vals:   dd 4.0, 9.0, 16.0, 25.0, 36.0, 49.0, 64.0, 81.0 ; 8 x IEEE-754 float32 inputs
    exp_v:  dd 2.0, 3.0,  4.0,  5.0,  6.0,  7.0,  8.0,  9.0 ; Expected square roots
    msg_ok: db "[+] [OPT AVX2 vs x87] 8-wide vsqrtps verified (2..9)!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    vmovaps   ymm0, [rel vals]          ; Aligned 256-bit load: YMM0 = 8 x float32 from [vals]
    vsqrtps   ymm0, ymm0                ; 8 IEEE-754 single-precision sqrts in parallel!
    vcmpeqps  ymm1, ymm0, [rel exp_v]   ; Packed == compare: YMM1 lane = 0xFFFFFFFF if equal, else 0
    vmovmskps eax, ymm1                 ; Pack bit 31 of each of 8 lanes into EAX[7:0] (zeros RAX[63:8])
    vzeroupper                          ; Clear upper 128 bits of YMM0..YMM15 (avoid AVX->SSE stall)
    cmp eax, 0xFF                       ; Verify all 8 bits are 1 (all 8 lanes matched expected!)
    jne .fail                           ; Macro-op fused: branch if any lane mismatched
    WRITE_FD STDOUT, msg_ok, len_ok     ; Print verification banner via sys_write
    EXIT_CODE 0                         ; Exit 0 (success)
.fail:
    EXIT_CODE 1                         ; Exit 1 (failure)
