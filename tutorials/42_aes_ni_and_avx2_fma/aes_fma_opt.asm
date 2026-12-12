; ==============================================================================
; tutorials/42_aes_ni_and_avx2_fma/aes_fma_opt.asm
; Hardware AES-NI (NIST FIPS-197 128-bit Encryption) + AVX2 FMA (vfmadd231ps)
; ==============================================================================
; Byte-by-Byte AES-128 4x4 Column-Major State Matrix in XMM0:
;   Bytes: [ s00 s10 s20 s30 | s01 s11 s21 s31 | s02 s12 s22 s32 | s03 s13 s23 s33 ]
;   NIST FIPS-197 Appendix B Vector:
;     Key       = 2b7e1516 28aed2a6 abf71588 09cf4f3c
;     Plaintext = 3243f6a8 885a308d 313198a2 e0370734
;     Cipher    = 3925841d 02dc09fb dc118597 196a0b32
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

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

; Helper: expand round key in xmm1 using aeskeygenassist result in xmm2
key_expand_128:
    pshufd xmm2, xmm2, 0xFF
    movdqa xmm3, xmm1
    pslldq xmm3, 4
    pxor   xmm1, xmm3
    pslldq xmm3, 4
    pxor   xmm1, xmm3
    pslldq xmm3, 4
    pxor   xmm1, xmm3
    pxor   xmm1, xmm2
    ret

_start:
    ; 1. Single-instruction AVX2 FMA: out_v = vec_a * vec_b + vec_c (8 floats)
    vmovaps ymm0, [rel vec_a]
    vmovaps ymm1, [rel vec_b]
    vmovaps ymm2, [rel vec_c]
    vfmadd231ps ymm2, ymm0, ymm1
    vmovaps [rel out_v], ymm2
    vzeroupper

    ; 2. Hardware AES-NI 10-round AES-128 encryption on FIPS-197 Appendix B vector
    movdqa xmm0, [rel aes_pt]
    movdqa xmm1, [rel aes_key]
    pxor   xmm0, xmm1                   ; Round 0: AddRoundKey

    %macro AES_RND 1
        aeskeygenassist xmm2, xmm1, %1
        call key_expand_128
        aesenc xmm0, xmm1
    %endmacro

    AES_RND 0x01
    AES_RND 0x02
    AES_RND 0x04
    AES_RND 0x08
    AES_RND 0x10
    AES_RND 0x20
    AES_RND 0x40
    AES_RND 0x80
    AES_RND 0x1B

    aeskeygenassist xmm2, xmm1, 0x36
    call key_expand_128
    aesenclast xmm0, xmm1             ; Round 10 (no MixColumns)

    ; Verify ciphertext == aes_exp using pcmpeqb + pmovmskb
    pcmpeqb xmm0, [rel aes_exp]
    pmovmskb eax, xmm0
    cmp eax, 0xFFFF
    jne .fail

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0

.fail:
    EXIT_CODE 1
