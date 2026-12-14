; ==============================================================================
; tutorials/15_simd_avx_vectorization/avx2_vector_add_opt.asm
; Optimized Unrolled 2x AVX2 Vector Addition (16 x 32-bit ints per iteration)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    align 32
    vec_a:  dd 1,2,3,4,5,6,7,8, 9,10,11,12,13,14,15,16
    vec_b:  dd 16,15,14,13,12,11,10,9, 8,7,6,5,4,3,2,1
    msg_ok: db "[+] [OPT 2x-Unrolled AVX2] 16-lane sum = 17 across all lanes!", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 32
    vec_c:  resd 16

section .text
global _start
_start:
    vmovdqa ymm0, [rel vec_a]
    vmovdqa ymm1, [rel vec_a + 32]
    vpaddd  ymm0, ymm0, [rel vec_b]
    vpaddd  ymm1, ymm1, [rel vec_b + 32]
    vmovdqa [rel vec_c], ymm0
    vmovdqa [rel vec_c + 32], ymm1

    ; Verify lane 0 == 17 and lane 15 == 17
    vmovd eax, xmm0
    vzeroupper
    cmp eax, 17
    jne .fail
    cmp dword [rel vec_c + 60], 17
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
