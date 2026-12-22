; ==============================================================================
; lib/simd.inc — Shared AVX2 / SSE Vector Macros
; ==============================================================================
;
; CPU EXECUTION VISUAL: AVX2 256-BIT SIMD VECTOR LANES & VZEROUPPER TRANSITION
; ------------------------------------------------------------------------------
;   YMM0 (256 bits = 32 bytes processed per single instruction!)
;   ┌────────┬────────┬────────┬────────┬───...───┬────────┐
;   │ byte31 │ byte30 │ byte29 │ byte28 │         │ byte 0 │
;   └────────┴────────┴────────┴────────┴───...───┴────────┘
;       │        │        │        │                  │
;       ▼        ▼        ▼        ▼                  ▼
;   vpcmpeqb ymm0, ymm0, ymm15  (32 parallel byte comparisons in 1 clock!)
;       │
;       ▼
;   vpmovmskb ecx, ymm0         (packs 32 sign bits -> 32-bit GPR mask in ECX)
;       │
;       ▼
;   tzcnt ecx, ecx              (hardware bit-scan finds first matching byte idx)
;
;   Why vzeroupper? Clears YMM[255:128] so legacy SSE code avoids AVX->SSE
;   register state save/restore stall penalties in the CPU rename engine.
; ==============================================================================
%ifndef LIB_SIMD_INC
%define LIB_SIMD_INC

; Zero %2 * 32 bytes at %1 (must be 32-byte aligned for vmovdqa!)
; Clobbers: YMM0, RDI, RCX, RFLAGS.
%macro AVX2_MEMZERO_32 2
    vpxor ymm0, ymm0, ymm0  ; Zero all 256 bits of YMM0 via register-renaming idiom
    lea rdi, [%1]           ; RDI = base destination pointer
    mov ecx, %2             ; ECX = number of 32-byte vector chunks
%%lp:
    vmovdqa [rdi], ymm0     ; Aligned 32-byte store to memory/cache line
    add rdi, 32             ; Advance destination pointer by 256 bits
    dec ecx                 ; Decrement chunk counter; updates ZF
    jnz %%lp                ; Macro-fused loop jump while chunks remain
    vzeroupper              ; Clean upper 128 bits of YMM regs before SSE/ABI return
%endmacro

; Compute strlen(%1) into RAX using AVX2 vpcmpeqb + tzcnt.
; Scans 32 bytes per iteration without branch mispredictions per character.
; Clobbers: YMM0, YMM15, RDI, RAX, RCX, RFLAGS. Returns: length in RAX.
%macro AVX2_STRLEN 1
    lea rdi, [%1]           ; RDI = start of NUL-terminated string
    vpxor ymm15, ymm15, ymm15 ; YMM15 = 32 zero bytes (0x00 * 32)
    xor eax, eax            ; RAX = byte offset = 0
%%lp:
    vmovdqu ymm0, [rdi + rax] ; Unaligned 32-byte load (handles arbitrary string addr)
    vpcmpeqb ymm0, ymm0, ymm15 ; Each byte lane becomes 0xFF if == 0x00, else 0x00
    vpmovmskb ecx, ymm0     ; Extract MSB of each of 32 bytes into 32-bit mask ECX
    test ecx, ecx           ; Any NUL byte present in this 32-byte chunk?
    jnz %%found             ; Branch taken only once at end of string
    add rax, 32             ; Advance offset by 32 bytes
    jmp %%lp                ; Continue scanning next 32 bytes
%%found:
    tzcnt ecx, ecx          ; Count trailing zero bits -> index (0..31) of first NUL
    add rax, rcx            ; Total string length = chunk_offset + bit_index
    vzeroupper              ; Avoid AVX-to-SSE transition penalty
%endmacro

%endif
