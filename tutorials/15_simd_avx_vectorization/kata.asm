; Kata (15_simd_avx_vectorization): Add 8 dwords in YMM0 + YMM1 with vpaddd
;
; CPU Execution Visual (256-bit AVX2 SIMD Lane Topology + vzeroupper):
; ┌───────────────────────────────────────────────────────────────────────────┐
; │ YMM0 (256-bit): [ d7 | d6 | d5 | d4 | d3 | d2 | d1 | d0 ]  (8 x 32-bit)   │
; │ a[0..7]:        [  8 |  7 |  6 |  5 |  4 |  3 |  2 |  1 ]                 │
; │ b[0..7]:        [  0 |  0 |  0 |  0 |  0 |  0 |  0 | 41 ]                 │
; │ [TODO] vpaddd:  add 8 dwords in parallel in 1 cycle -> d0 = 1 + 41 = 42   │
; │ [TODO] vmovd:   extract lane 0 (XMM0[31:0]) -> EDI (zero-extends RDI)     │
; └───────────────────────────────────────────────────────────────────────────┘
;   vzeroupper ──> zeros YMM0..YMM15[255:128] to avoid AVX-to-SSE stall
;   syscall    ──> Ring 3 -> Ring 0 sys_exit(RDI) with RAX = 60
section .data                               ; Initialized read/write data segment
align 32                                    ; Align to 32-byte boundary for aligned AVX2 vmovdqa load
a: dd 1,2,3,4,5,6,7,8                       ; 8 x 32-bit dwords (256 bits total) in vector a
b: dd 41,0,0,0,0,0,0,0                      ; 8 x 32-bit dwords (256 bits total) in vector b
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    ; TODO: vmovdqa + vpaddd + vmovd edi, xmm0
    vzeroupper                              ; Clear upper 128 bits of YMM0-YMM15; prevents AVX-SSE transition penalty
    mov eax, 60                             ; RAX = 60 (sys_exit); 32-bit write zero-extends RAX[63:32]
    syscall                                 ; Trap Ring 3 -> Ring 0: RCX<-RIP, R11<-RFLAGS, RIP<-IA32_LSTAR
