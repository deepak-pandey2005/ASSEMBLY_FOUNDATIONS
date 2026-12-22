; Kata Solution (15_simd_avx_vectorization): Add 8 dwords in YMM0 + YMM1 with vpaddd
;
; CPU Execution Visual (256-bit AVX2 8-Lane Vector Addition):
; ┌───────────────────────────────────────────────────────────────────────────┐
; │ YMM0 <- [a]:   [  8 |  7 |  6 |  5 |  4 |  3 |  2 |  1 ]  (32B aligned)   │
; │      +  [b]:   [  0 |  0 |  0 |  0 |  0 |  0 |  0 | 41 ]  (memory op)     │
; │ ───────────────┼────┼────┼────┼────┼────┼────┼────┼────┼───────────────── │
; │ vpaddd YMM0:   [  8 |  7 |  6 |  5 |  4 |  3 |  2 | 42 ]  (8 parallel ALUs)│
; └───────────────────────────────────────────────────────────────────────────┘
;        │ vmovd edi, xmm0 (extracts lane 0 = 42, zero-extends RDI[63:32])
;        v
;   vzeroupper ──> clears YMM0..YMM15[255:128] ──> mov eax, 60 ──> syscall (exit 42)
section .data                               ; Initialized read/write data segment
align 32                                    ; Align to 32-byte boundary (required by vmovdqa)
a: dd 1,2,3,4,5,6,7,8                       ; 8 x 32-bit dwords (32 bytes) in vector a
b: dd 41,0,0,0,0,0,0,0                      ; 8 x 32-bit dwords (32 bytes) in vector b
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    vmovdqa ymm0, [rel a]                   ; Aligned 256-bit RIP-relative load: YMM0 = a[0..7]
    vpaddd ymm0, ymm0, [rel b]              ; 8x parallel 32-bit int add: YMM0[i] += b[i] (no RFLAGS)
    vmovd edi, xmm0                         ; Extract low 32-bit lane (42) to EDI; zeros RDI[63:32]
    vzeroupper                              ; Clear upper 128 bits of YMM0-YMM15 (avoid AVX-SSE stall)
    mov eax, 60                             ; RAX = 60 (sys_exit); 32-bit write zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: sys_exit(42)
