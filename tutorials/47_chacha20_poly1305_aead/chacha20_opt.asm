; ==============================================================================
; tutorials/47_chacha20_poly1305_aead/chacha20_opt.asm
; SIMD Row-Parallel ChaCha20 (4 columns in parallel in XMM0..XMM3!)
; ==============================================================================
;
; CPU SIMD ARX EXECUTION VISUAL (4x4 Matrix in XMM0..XMM3, 10 Double-Rounds):
; +----------------------------------------------------------------------------+
; | XMM0 (Row 0): [ s0  | s1  | s2  | s3  ]  ("expand 32-byte k")              |
; | XMM1 (Row 1): [ s4  | s5  | s6  | s7  ]  (Key[0..3])                       |
; | XMM2 (Row 2): [ s8  | s9  | s10 | s11 ]  (Key[4..7])                       |
; | XMM3 (Row 3): [ s12 | s13 | s14 | s15 ]  (Counter + 96-bit Nonce)          |
; |                                                                            |
; | Each Double-Round (ECX = 10 -> 1):                                         |
; |   1. Column Round: SIMD_QR_PASS operates on all 4 columns vertically:      |
; |        a+=b; d^=a; d<<<=16 (1-insn pshufb!)                                |
; |        c+=d; b^=c; b<<<=12 (pslld+psrld+por)                               |
; |        a+=b; d^=a; d<<<=8  (1-insn pshufb!)                                |
; |        c+=d; b^=c; b<<<=7  (pslld+psrld+por)                               |
; |   2. Diagonalize : pshufd XMM1<<<1, XMM2<<<2, XMM3<<<3                     |
; |   3. Diagonal Rnd: SIMD_QR_PASS operates on all 4 diagonals in parallel    |
; |   4. Un-rotate   : pshufd XMM1>>>1, XMM2>>>2, XMM3>>>3                     |
; | Finalize: paddd XMM0, [init_state+0] --> movd EAX, XMM0 == 0xE4E7F110      |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte 4x4 32-Bit ChaCha20 State Matrix (64 Bytes):
;   XMM0 = Row 0: [ c0  c1  c2  c3 ]  ("expand 32-byte k")
;   XMM1 = Row 1: [ k0  k1  k2  k3 ]  (Key bytes 0..15)
;   XMM2 = Row 2: [ k4  k5  k6  k7 ]  (Key bytes 16..31)
;   XMM3 = Row 3: [ ctr n0  n1  n2 ]  (Block counter + 96-bit Nonce)
; ==============================================================================
%include "../../lib/io.inc"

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

; Rotate 4x 32-bit lanes of %1 left by %2 bits using XMM4 as scratch
%macro SIMD_ROTL 2
    movdqa xmm4, %1                 ; Copy all 4 dwords to XMM4
    pslld  %1, %2                   ; Shift each 32-bit lane left by %2
    psrld  xmm4, 32 - (%2)          ; Shift each 32-bit lane right by (32 - %2)
    por    %1, xmm4                 ; Merge shifted halves -> 32-bit rotate left
%endmacro

; 4-wide ChaCha20 Quarter-Round on rows XMM0(a), XMM1(b), XMM2(c), XMM3(d)
%macro SIMD_QR_PASS 0
    paddd  xmm0, xmm1               ; a += b (4 lanes in parallel)
    pxor   xmm3, xmm0               ; d ^= a
    pshufb xmm3, xmm14              ; d <<<= 16 via SSSE3 byte-shuffle (1 uop, no scratch!)

    paddd  xmm2, xmm3               ; c += d
    pxor   xmm1, xmm2               ; b ^= c
    SIMD_ROTL xmm1, 12              ; b <<<= 12

    paddd  xmm0, xmm1               ; a += b
    pxor   xmm3, xmm0               ; d ^= a
    pshufb xmm3, xmm15              ; d <<<= 8 via SSSE3 byte-shuffle (1 uop!)

    paddd  xmm2, xmm3               ; c += d
    pxor   xmm1, xmm2               ; b ^= c
    SIMD_ROTL xmm1, 7               ; b <<<= 7
%endmacro

_start:
    movdqa xmm0, [rel init_state + 0]  ; Load Row 0 (constants)
    movdqa xmm1, [rel init_state + 16] ; Load Row 1 (key[0..3])
    movdqa xmm2, [rel init_state + 32] ; Load Row 2 (key[4..7])
    movdqa xmm3, [rel init_state + 48] ; Load Row 3 (counter + nonce)
    movdqa xmm14, [rel rot16_mask]     ; XMM14 = SSSE3 shuffle mask for 16-bit rotate
    movdqa xmm15, [rel rot8_mask]      ; XMM15 = SSSE3 shuffle mask for 8-bit rotate

    mov ecx, 10                     ; 10 double-rounds = 20 ChaCha20 rounds
.rnd:
    ; Column round (all 4 columns in parallel)
    SIMD_QR_PASS
    ; Align diagonals by rotating dwords within rows:
    ;   Row1 <<< 1 (imm=0x39 = 00_11_10_01b), Row2 <<< 2 (0x4E), Row3 <<< 3 (0x93)
    pshufd xmm1, xmm1, 0x39
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x93
    ; Diagonal round (all 4 diagonals in parallel)
    SIMD_QR_PASS
    ; Un-rotate rows back to column alignment
    pshufd xmm1, xmm1, 0x93
    pshufd xmm2, xmm2, 0x4E
    pshufd xmm3, xmm3, 0x39
    dec ecx                         ; Decrement round counter (sets ZF)
    jnz .rnd                        ; Macro-op fused loop branch

    paddd xmm0, [rel init_state + 0] ; Feed-forward: add original Row 0 to final Row 0
    movd  eax, xmm0                 ; Extract state[0] (32-bit) into EAX (zero-extends RAX)
    cmp   eax, 0xE4E7F110           ; Verify RFC 8439 Sec 2.3.2 keystream word 0
    jne   .fail
    WRITE_FD STDOUT, msg_ok, len_ok ; Print success message
    EXIT_CODE 0                     ; sys_exit(0)
.fail:
    EXIT_CODE 1                     ; sys_exit(1) on mismatch
