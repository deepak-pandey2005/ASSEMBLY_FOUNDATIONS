; ==============================================================================
; tutorials/47_chacha20_poly1305_aead/chacha20_opt.asm
; SIMD Row-Parallel ChaCha20 (4 columns in parallel in XMM0..XMM3!)
; ==============================================================================
; Byte-by-Byte 4x4 32-Bit ChaCha20 State Matrix (64 Bytes):
;   XMM0 = Row 0: [ c0  c1  c2  c3 ]  ("expand 32-byte k")
;   XMM1 = Row 1: [ k0  k1  k2  k3 ]  (Key bytes 0..15)
;   XMM2 = Row 2: [ k4  k5  k6  k7 ]  (Key bytes 16..31)
;   XMM3 = Row 3: [ ctr n0  n1  n2 ]  (Block counter + 96-bit Nonce)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 16
    init_state:
        dd 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574
        dd 0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c
        dd 0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c
        dd 0x00000001, 0x09000000, 0x4a000000, 0x00000000
    rot16_mask: db 2,3,0,1, 6,7,4,5, 10,11,8,9, 14,15,12,13
    rot8_mask:  db 3,0,1,2, 7,4,5,6, 11,8,9,10, 15,12,13,14
    msg_ok: db "[+] [OPT SIMD ChaCha20] 4-column parallel SSE/AVX verified (0xE4E7F110)!", 10
    len_ok: equ $ - msg_ok

section .text
global _start

%macro SIMD_ROTL 2
    movdqa xmm4, %1
    pslld  %1, %2
    psrld  xmm4, 32 - (%2)
    por    %1, xmm4
%endmacro

%macro SIMD_QR_PASS 0
    paddd  xmm0, xmm1
    pxor   xmm3, xmm0
    pshufb xmm3, xmm14                  ; rotl 16 in 1 instruction!

    paddd  xmm2, xmm3
    pxor   xmm1, xmm2
    SIMD_ROTL xmm1, 12

    paddd  xmm0, xmm1
    pxor   xmm3, xmm0
    pshufb xmm3, xmm15                  ; rotl 8 in 1 instruction!

    paddd  xmm2, xmm3
    pxor   xmm1, xmm2
    SIMD_ROTL xmm1, 7
%endmacro

_start:
    movdqa xmm0, [rel init_state + 0]
    movdqa xmm1, [rel init_state + 16]
    movdqa xmm2, [rel init_state + 32]
    movdqa xmm3, [rel init_state + 48]
    movdqa xmm14, [rel rot16_mask]
    movdqa xmm15, [rel rot8_mask]

    mov ecx, 10
.rnd:
    ; Column round (all 4 columns in parallel)
    SIMD_QR_PASS
    ; Align diagonals: Row1 <<< 1, Row2 <<< 2, Row3 <<< 3
    pshufd xmm1, xmm1, 0x39
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x93
    ; Diagonal round (all 4 diagonals in parallel)
    SIMD_QR_PASS
    ; Un-rotate rows
    pshufd xmm1, xmm1, 0x93
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x39
    dec ecx
    jnz .rnd

    paddd xmm0, [rel init_state + 0]
    movd  eax, xmm0
    cmp   eax, 0xE4E7F110
    jne   .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
