; ==============================================================================
; tutorials/15_simd_avx_vectorization/avx2_vector_add_opt.asm
; Optimized Unrolled 2x AVX2 Vector Addition (16 x 32-bit ints per iteration)
; ==============================================================================
;
; CPU EXECUTION VISUAL (2x-Unrolled Aligned AVX2 Pipeline + Memory-Operand Fusion):
; ------------------------------------------------------------------------------
;   align 32 guarantees 32-byte alignment -> enables vmovdqa (aligned load/store)
;   and eliminates 64-byte cache-line split penalties!
;
;   Dual-Port SIMD Execution (2x Unrolling hides load-to-use latency):
;     Port 2/3 (Load)          Port 0/1 (Vector ALU)       Port 4 (Store)
;     +--------------------+   +-----------------------+   +------------------+
;     | vmovdqa ymm0,[a]   |-->| vpaddd ymm0,ymm0,[b]  |-->| vmovdqa [c],ymm0 |
;     | vmovdqa ymm1,[a+32]|-->| vpaddd ymm1,ymm1,[b+32|-->| vmovdqa [c+32],y1|
;     +--------------------+   +-----------------------+   +------------------+
;       Lanes 0..7  in YMM0      (Micro-op fused load+add)   16x 32-bit ints
;       Lanes 8..15 in YMM1      All 16 lanes == 17!         written in 2 uops
;
;   Scalar Extraction & Branch Check:
;     vmovd eax, xmm0 -> EAX = lane 0 (17) -> vzeroupper -> cmp/jne -> sys_write
; ==============================================================================
%include "../../lib/io.inc"

section .data
    align 32                    ; Align to 32-byte boundary (required for vmovdqa; prevents cache-line splits)
    vec_a:  dd 1,2,3,4,5,6,7,8, 9,10,11,12,13,14,15,16     ; 64 bytes = 2 x 256-bit YMM vectors
    vec_b:  dd 16,15,14,13,12,11,10,9, 8,7,6,5,4,3,2,1     ; Complementary values: every pair sums to 17
    msg_ok: db "[+] [OPT 2x-Unrolled AVX2] 16-lane sum = 17 across all lanes!", 10
    len_ok: equ $ - msg_ok

section .bss
    alignb 32                   ; Align BSS symbol to 32 bytes for aligned 256-bit vmovdqa store
    vec_c:  resd 16             ; Reserve 16 x 4 = 64 bytes for output vector

section .text
global _start
_start:
    ; Load both 256-bit halves using RIP-relative addressing ([rel ...])
    ; RIP-relative addressing is PIC-safe and avoids 64-bit absolute relocations.
    vmovdqa ymm0, [rel vec_a]       ; YMM0 <- vec_a[0..7]  (aligned 32-byte load; #GP if unaligned!)
    vmovdqa ymm1, [rel vec_a + 32]  ; YMM1 <- vec_a[8..15] (independent register -> breaks false deps)

    ; Memory-operand vpaddd: CPU micro-fuses load from [vec_b] with 8-lane packed 32-bit add
    vpaddd  ymm0, ymm0, [rel vec_b]       ; YMM0[i] += vec_b[i] for lanes 0..7  (all = 17)
    vpaddd  ymm1, ymm1, [rel vec_b + 32]  ; YMM1[i] += vec_b[i+8] for lanes 8..15 (all = 17)

    ; Store both 256-bit results to aligned output buffer
    vmovdqa [rel vec_c], ymm0       ; [vec_c + 0..31]  <- YMM0
    vmovdqa [rel vec_c + 32], ymm1  ; [vec_c + 32..63] <- YMM1

    ; Verify lane 0 == 17 and lane 15 == 17
    vmovd eax, xmm0             ; Extract lowest 32-bit lane (lane 0) of XMM0/YMM0 into EAX (zeros upper RAX)
    vzeroupper                  ; Clear upper 128 bits of YMM0..YMM15 to avoid AVX->SSE transition penalty
    cmp eax, 17                 ; Compare EAX - 17; sets ZF=1 if equal (macro-op fuses with jne)
    jne .fail                   ; Branch if ZF == 0 (unexpected lane 0 sum)
    cmp dword [rel vec_c + 60], 17 ; Compare lane 15 (offset 15 * 4 = 60 bytes) directly from memory
    jne .fail                   ; Branch if ZF == 0 (unexpected lane 15 sum)
    WRITE_FD STDOUT, msg_ok, len_ok ; Invoke sys_write(1, msg_ok, len_ok) via io.inc macro
    EXIT_CODE 0                 ; Invoke sys_exit(0) via io.inc macro
.fail:
    EXIT_CODE 1                 ; Invoke sys_exit(1) on verification failure
