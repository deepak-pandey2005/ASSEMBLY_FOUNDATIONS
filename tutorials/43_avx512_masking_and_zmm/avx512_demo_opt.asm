; ==============================================================================
; tutorials/43_avx512_masking_and_zmm/avx512_demo_opt.asm
; AVX-512 512-Bit ZMM + Opmask k1 Zero-Masking ({k1}{z}) with CPUID Dispatch
; Falls back to AVX2 256-bit masked addition if CPUID.7.0:EBX[16] (AVX512F)==0
; ==============================================================================
;
; CPU DISPATCH & 512-BIT ZMM EXECUTION VISUAL:
; +----------------------------------------------------------------------------+
; | CPUID(EAX=7, ECX=0) --> bt EBX, 16 (AVX512F feature bit -> CF)             |
; |   |                                                                        |
; |   +-- CF=1 (AVX-512F Supported) ----------------------------------------+  |
; |   |   k1 = 0x5555 = 0101_0101_0101_0101b (even lanes=1, odd lanes=0)    |  |
; |   |   ZMM1: [16 | 15 | ... |  4 |  3 |  2 |  1] (16 x 32-bit dwords)    |  |
; |   |   ZMM2: [10 | 10 | ... | 10 | 10 | 10 | 10]                         |  |
; |   |   vpaddd zmm0 {k1}{z}, zmm1, zmm2  (EVEX-encoded zero-masking)      |  |
; |   |   ZMM0: [ 0 | 25 | ... |  0 | 13 |  0 | 11] --> vpcmpeqd k2 --> 0xFFFF |
; |   |                                                                     |  |
; |   +-- CF=0 (AVX2 Fallback: two 256-bit halves) -------------------------+  |
; |       YMM0 = (arr_a[0..7] + arr_b[0..7]) & [-1, 0, -1, 0, ...]          |  |
; |       YMM1 = (arr_a[8..15]+ arr_b[8..15])& [-1, 0, -1, 0, ...]          |  |
; |       vpcmpeqd + vpmovmskb == -1 (0xFFFFFFFF) on both halves            |  |
; +----------------------------------------------------------------------------+
;
; Byte-by-Byte 512-Bit ZMM Register Layout (16 x 32-bit dwords = 64 bytes):
;   [L0..L3 (16B)] [L4..L7 (16B)] [L8..L11 (16B)] [L12..L15 (16B)]
;   Opmask k1 = 0x5555 (0101_0101_0101_0101b):
;     {k1}{z} computes L[i] = (mask[i]) ? a[i] + b[i] : 0 in ONE instruction!
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 64
    arr_a: dd 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16
    arr_b: dd 10,10,10,10,10,10,10,10,10,10,10,10,10,10,10,10
    exp_v: dd 11,0,13,0,15,0,17,0,19,0,21,0,23,0,25,0
    avx2_mask_lo: dd -1, 0, -1, 0, -1, 0, -1, 0

    msg_512: db "[+] [OPT AVX-512] 512-bit ZMM + {k1}{z} opmask verified!", 10
    len_512: equ $ - msg_512
    msg_fb:  db "[+] [OPT AVX-512->AVX2] CPUID AVX512F=0; AVX2 256-bit masked fallback verified!", 10
    len_fb:  equ $ - msg_fb

section .bss
    alignb 64
    out_arr: resd 16

section .text
global _start
_start:
    ; Check CPUID leaf 7, subleaf 0: EBX bit 16 = AVX512F (clobbers EAX, EBX, ECX, EDX)
    mov eax, 7                      ; EAX = 7 (Structured Extended Feature Flags leaf)
    xor ecx, ecx                    ; ECX = 0 (subleaf 0; zero-extends RCX)
    cpuid                           ; Serializing instruction; returns feature bits in EBX/ECX/EDX
    bt  ebx, 16                     ; Bit Test: copies EBX[16] (AVX512F) into RFLAGS.CF
    jnc .avx2_fallback              ; If CF=0 (no AVX-512F), branch to 256-bit AVX2 path

    ; --- Native AVX-512F Path (EVEX 512-bit encoding) ---
    mov eax, 0x5555                 ; 16-bit mask: bits 0,2,4,6,8,10,12,14 set (even lanes)
    kmovw k1, eax                   ; Load 16-bit opmask register k1 from EAX
    vmovdqa32 zmm1, [rel arr_a]     ; 64-byte aligned load of 16 dwords into ZMM1
    vmovdqa32 zmm2, [rel arr_b]     ; 64-byte aligned load of 16 dwords into ZMM2
    vpaddd    zmm0 {k1}{z}, zmm1, zmm2 ; EVEX zero-masking: lane[i] = k1[i] ? zmm1[i]+zmm2[i] : 0
    vmovdqa32 [rel out_arr], zmm0   ; Store all 16 dwords (64B) to out_arr

    vpcmpeqd k2, zmm0, [rel exp_v]  ; Compare 16 dwords -> 16-bit result mask in k2
    kmovw eax, k2                   ; Move k2 mask to EAX (zero-extends RAX[63:16]=0)
    vzeroupper                      ; Clear upper YMM/ZMM state to avoid AVX->SSE penalties
    cmp eax, 0xFFFF                 ; All 16 lanes equal iff k2 == 0xFFFF
    jne .fail
    WRITE_FD STDOUT, msg_512, len_512
    EXIT_CODE 0

.avx2_fallback:
    ; Process lower 8 dwords (256-bit YMM0)
    vmovdqa ymm3, [rel avx2_mask_lo] ; Mask [-1, 0, -1, 0, -1, 0, -1, 0] in YMM3
    vmovdqa ymm0, [rel arr_a]       ; Load arr_a[0..7] into YMM0
    vpaddd  ymm0, ymm0, [rel arr_b] ; YMM0 = arr_a[0..7] + arr_b[0..7] (8x 32-bit add)
    vpand   ymm0, ymm0, ymm3        ; Zero out odd lanes using bitwise AND with mask
    vmovdqa [rel out_arr], ymm0     ; Store lower 32 bytes

    ; Process upper 8 dwords (256-bit YMM1)
    vmovdqa ymm1, [rel arr_a + 32]  ; Load arr_a[8..15] into YMM1
    vpaddd  ymm1, ymm1, [rel arr_b + 32] ; YMM1 = arr_a[8..15] + arr_b[8..15]
    vpand   ymm1, ymm1, ymm3        ; Zero out odd lanes
    vmovdqa [rel out_arr + 32], ymm1 ; Store upper 32 bytes

    ; Verify both 256-bit halves == exp_v
    vpcmpeqd ymm0, ymm0, [rel exp_v]      ; All-1s (0xFF bytes) if lower 8 lanes match
    vpcmpeqd ymm1, ymm1, [rel exp_v + 32] ; All-1s (0xFF bytes) if upper 8 lanes match
    vpmovmskb eax, ymm0             ; Extract 32 MSB bits into EAX (0xFFFFFFFF == -1)
    vpmovmskb edx, ymm1             ; Extract 32 MSB bits into EDX (0xFFFFFFFF == -1)
    vzeroupper                      ; Clear upper YMM state
    cmp eax, -1                     ; Check lower 32 bytes matched
    jne .fail
    cmp edx, -1                     ; Check upper 32 bytes matched
    jne .fail
    WRITE_FD STDOUT, msg_fb, len_fb
    EXIT_CODE 0

.fail:
    EXIT_CODE 1
