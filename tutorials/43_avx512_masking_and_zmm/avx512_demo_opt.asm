; ==============================================================================
; tutorials/43_avx512_masking_and_zmm/avx512_demo_opt.asm
; AVX-512 512-Bit ZMM + Opmask k1 Zero-Masking ({k1}{z}) with CPUID Dispatch
; Falls back to AVX2 256-bit masked addition if CPUID.7.0:EBX[16] (AVX512F)==0
; ==============================================================================
; Byte-by-Byte 512-Bit ZMM Register Layout (16 x 32-bit dwords = 64 bytes):
;   [L0..L3 (16B)] [L4..L7 (16B)] [L8..L11 (16B)] [L12..L15 (16B)]
;   Opmask k1 = 0x5555 (0101_0101_0101_0101b):
;     {k1}{z} computes L[i] = (mask[i]) ? a[i] + b[i] : 0 in ONE instruction!
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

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
    ; Check CPUID leaf 7, subleaf 0: EBX bit 16 = AVX512F
    mov eax, 7
    xor ecx, ecx
    cpuid
    bt  ebx, 16
    jnc .avx2_fallback

    ; --- Native AVX-512F Path ---
    mov eax, 0x5555
    kmovw k1, eax
    vmovdqa32 zmm1, [rel arr_a]
    vmovdqa32 zmm2, [rel arr_b]
    vpaddd    zmm0 {k1}{z}, zmm1, zmm2
    vmovdqa32 [rel out_arr], zmm0

    vpcmpeqd k2, zmm0, [rel exp_v]
    kmovw eax, k2
    vzeroupper
    cmp eax, 0xFFFF
    jne .fail
    WRITE_FD STDOUT, msg_512, len_512
    EXIT_CODE 0

.avx2_fallback:
    vmovdqa ymm3, [rel avx2_mask_lo]
    vmovdqa ymm0, [rel arr_a]
    vpaddd  ymm0, ymm0, [rel arr_b]
    vpand   ymm0, ymm0, ymm3
    vmovdqa [rel out_arr], ymm0

    vmovdqa ymm1, [rel arr_a + 32]
    vpaddd  ymm1, ymm1, [rel arr_b + 32]
    vpand   ymm1, ymm1, ymm3
    vmovdqa [rel out_arr + 32], ymm1

    ; Verify both 256-bit halves == exp_v
    vpcmpeqd ymm0, ymm0, [rel exp_v]
    vpcmpeqd ymm1, ymm1, [rel exp_v + 32]
    vpmovmskb eax, ymm0
    vpmovmskb edx, ymm1
    vzeroupper
    cmp eax, -1
    jne .fail
    cmp edx, -1
    jne .fail
    WRITE_FD STDOUT, msg_fb, len_fb
    EXIT_CODE 0

.fail:
    EXIT_CODE 1
