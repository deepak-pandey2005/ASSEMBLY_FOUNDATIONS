; Kata (15_simd_avx_vectorization): Add 8 dwords in YMM0 + YMM1 with vpaddd
section .data
align 32
a: dd 1,2,3,4,5,6,7,8
b: dd 41,0,0,0,0,0,0,0
section .text
global _start
_start:
    ; TODO: vmovdqa + vpaddd + vmovd edi, xmm0
    vzeroupper
    mov eax, 60
    syscall
