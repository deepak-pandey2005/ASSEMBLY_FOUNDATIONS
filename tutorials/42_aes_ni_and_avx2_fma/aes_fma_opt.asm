; ==============================================================================
; tutorials/42_aes_ni_and_avx2_fma/aes_fma_opt.asm
; Hardware AES-NI (NIST FIPS-197 128-bit Encryption) + AVX2 FMA (vfmadd231ps)
; ==============================================================================
;
; CPU SIMD & CRYPTO EXECUTION PIPELINE:
; +----------------------------------------------------------------------------+
; | PART 1: AVX2 FMA (256-bit YMM, 8x IEEE-754 single-precision floats)        |
; |   YMM0: [ f7 | f6 | f5 | f4 | f3 | f2 | f1 | f0 ]  (vec_a)                 |
; |   YMM1: [ 2. | 2. | 2. | 2. | 2. | 2. | 2. | 2. ]  (vec_b)                 |
; |   YMM2: [ .5 | .5 | .5 | .5 | .5 | .5 | .5 | .5 ]  (vec_c)                 |
; |          |    |    |    |    |    |    |    |                              |
; |          v    v    v    v    v    v    v    v    vfmadd231ps (1 rounding)  |
; |   YMM2 = (YMM0 * YMM1) + YMM2  --> stored to out_v; vzeroupper clears YMM  |
; +----------------------------------------------------------------------------+
; | PART 2: AES-NI Hardware Pipeline (128-bit XMM0=State, XMM1=RoundKey)       |
; |   XMM0 = aes_pt ^ aes_key                        (Round 0: AddRoundKey)    |
; |   Loop rcon in {01,02,04,08,10,20,40,80,1B}:                               |
; |     aeskeygenassist XMM2, XMM1, rcon  --> RotWord + SubWord ^ rcon         |
; |     key_expand_128                    --> XMM1 = next 128-bit RoundKey     |
; |     aesenc XMM0, XMM1                 --> ShiftRows+SubBytes+MixCols^Key   |
; |   Round 10 (rcon=0x36):                                                    |
; |     aesenclast XMM0, XMM1             --> ShiftRows+SubBytes^Key (no Mix)  |
; |   Verify: pcmpeqb XMM0, [aes_exp] --> pmovmskb EAX --> 0xFFFF == all match |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte AES-128 4x4 Column-Major State Matrix in XMM0:
;   Bytes: [ s00 s10 s20 s30 | s01 s11 s21 s31 | s02 s12 s22 s32 | s03 s13 s23 s33 ]
;   NIST FIPS-197 Appendix B Vector:
;     Key       = 2b7e1516 28aed2a6 abf71588 09cf4f3c
;     Plaintext = 3243f6a8 885a308d 313198a2 e0370734
;     Cipher    = 3925841d 02dc09fb dc118597 196a0b32
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 32
    vec_a: dd 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0
    vec_b: dd 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0
    vec_c: dd 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5

    align 16
    aes_pt:  db 0x32,0x43,0xf6,0xa8,0x88,0x5a,0x30,0x8d,0x31,0x31,0x98,0xa2,0xe0,0x37,0x07,0x34
    aes_key: db 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
    aes_exp: db 0x39,0x25,0x84,0x1d,0x02,0xdc,0x09,0xfb,0xdc,0x11,0x85,0x97,0x19,0x6a,0x0b,0x32

    msg_ok:  db "[+] [OPT AES-NI + FMA] NIST FIPS-197 AES-128 & AVX2 FMA verified!", 10
    len_ok:  equ $ - msg_ok

section .bss
    alignb 32
    out_v: resd 8

section .text
global _start

; ------------------------------------------------------------------------------
; Helper: AES-128 Key Schedule Expansion
;   Inputs : XMM1 = current 128-bit round key [W3 | W2 | W1 | W0]
;            XMM2 = output of `aeskeygenassist` (dword[3] holds SubWord(RotWord(W3))^rcon)
;   Output : XMM1 = next 128-bit round key [W7 | W6 | W5 | W4]
;   Clobbers: XMM2, XMM3
; ------------------------------------------------------------------------------
key_expand_128:
    pshufd xmm2, xmm2, 0xFF         ; Broadcast dword[3] of XMM2 across all 4 32-bit lanes
    movdqa xmm3, xmm1               ; XMM3 = [W3 | W2 | W1 | W0]
    pslldq xmm3, 4                  ; Shift left 4 bytes: [W2 | W1 | W0 | 0]
    pxor   xmm1, xmm3               ; XMM1 = [W3^W2 | W2^W1 | W1^W0 | W0]
    pslldq xmm3, 4                  ; Shift left 4 bytes: [W1 | W0 | 0 | 0]
    pxor   xmm1, xmm3               ; XMM1 = [W3^W2^W1 | W2^W1^W0 | W1^W0 | W0]
    pslldq xmm3, 4                  ; Shift left 4 bytes: [W0 | 0 | 0 | 0]
    pxor   xmm1, xmm3               ; XMM1 = [W3^W2^W1^W0 | W2^W1^W0 | W1^W0 | W0]
    pxor   xmm1, xmm2               ; XOR every word with SubWord(RotWord(W3))^rcon
    ret

_start:
    ; 1. Single-instruction AVX2 FMA: out_v = vec_a * vec_b + vec_c (8 floats in parallel)
    vmovaps ymm0, [rel vec_a]       ; Aligned 256-bit load of 8 floats into YMM0
    vmovaps ymm1, [rel vec_b]       ; Aligned 256-bit load of 8 floats into YMM1
    vmovaps ymm2, [rel vec_c]       ; Aligned 256-bit load of 8 floats into YMM2
    vfmadd231ps ymm2, ymm0, ymm1    ; YMM2 = (YMM0 * YMM1) + YMM2 (fused, single IEEE rounding)
    vmovaps [rel out_v], ymm2       ; Store 8 computed floats to 32-byte aligned .bss buffer
    vzeroupper                      ; Zero upper 128 bits of YMM0..15 to avoid AVX-SSE penalty

    ; 2. Hardware AES-NI 10-round AES-128 encryption on FIPS-197 Appendix B vector
    movdqa xmm0, [rel aes_pt]       ; Load 128-bit plaintext block into XMM0 (16-byte aligned)
    movdqa xmm1, [rel aes_key]      ; Load 128-bit master key K0 into XMM1
    pxor   xmm0, xmm1               ; Round 0: AddRoundKey (State ^= K0)

    ; Macro: Expand K_i from K_{i-1} using round constant %1, then execute 1 AES round
    %macro AES_RND 1
        aeskeygenassist xmm2, xmm1, %1  ; Silicon S-box + RotWord + Rcon -> XMM2[127:96]
        call key_expand_128             ; Derive next 128-bit round key in XMM1
        aesenc xmm0, xmm1               ; ShiftRows -> SubBytes -> MixColumns -> AddRoundKey
    %endmacro

    AES_RND 0x01                    ; Round 1 (rcon = 0x01)
    AES_RND 0x02                    ; Round 2 (rcon = 0x02)
    AES_RND 0x04                    ; Round 3 (rcon = 0x04)
    AES_RND 0x08                    ; Round 4 (rcon = 0x08)
    AES_RND 0x10                    ; Round 5 (rcon = 0x10)
    AES_RND 0x20                    ; Round 6 (rcon = 0x20)
    AES_RND 0x40                    ; Round 7 (rcon = 0x40)
    AES_RND 0x80                    ; Round 8 (rcon = 0x80)
    AES_RND 0x1B                    ; Round 9 (rcon = 0x1B, GF(2^8) reduction mod 0x11B)

    aeskeygenassist xmm2, xmm1, 0x36 ; Round 10 key assist (rcon = 0x36)
    call key_expand_128             ; XMM1 = final round key K10
    aesenclast xmm0, xmm1           ; Round 10: ShiftRows -> SubBytes -> AddRoundKey (no MixCols)

    ; Verify ciphertext == aes_exp using SIMD byte compare + bitmask extraction
    pcmpeqb xmm0, [rel aes_exp]     ; Each matching byte -> 0xFF, mismatch -> 0x00
    pmovmskb eax, xmm0              ; Pack MSB of each of 16 bytes into EAX[15:0] (zero-ext RAX)
    cmp eax, 0xFFFF                 ; All 16 bytes matched iff EAX == 0xFFFF
    jne .fail                       ; Branch if any byte mismatched

    WRITE_FD STDOUT, msg_ok, len_ok ; Print success banner via sys_write(1, ...)
    EXIT_CODE 0                     ; sys_exit(0)

.fail:
    EXIT_CODE 1                     ; sys_exit(1) on verification failure
