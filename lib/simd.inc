; ==============================================================================
; lib/simd.inc — Shared AVX2 / SSE Vector Macros
; ==============================================================================
%ifndef LIB_SIMD_INC
%define LIB_SIMD_INC

; Zero %2 * 32 bytes at %1 (must be 32-byte aligned)
%macro AVX2_MEMZERO_32 2
    vpxor ymm0, ymm0, ymm0
    lea rdi, [%1]
    mov ecx, %2
%%lp:
    vmovdqa [rdi], ymm0
    add rdi, 32
    dec ecx
    jnz %%lp
    vzeroupper
%endmacro

; Compute strlen(%1) into RAX using AVX2 vpcmpeqb + tzcnt
%macro AVX2_STRLEN 1
    lea rdi, [%1]
    vpxor ymm15, ymm15, ymm15
    xor eax, eax
%%lp:
    vmovdqu ymm0, [rdi + rax]
    vpcmpeqb ymm0, ymm0, ymm15
    vpmovmskb ecx, ymm0
    test ecx, ecx
    jnz %%found
    add rax, 32
    jmp %%lp
%%found:
    tzcnt ecx, ecx
    add rax, rcx
    vzeroupper
%endmacro

%endif
