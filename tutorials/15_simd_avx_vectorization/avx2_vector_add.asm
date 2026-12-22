; ==============================================================================
; Program: avx2_vector_add.asm
; Description: 256-bit SIMD vector addition of 8 32-bit integers in parallel
; Architecture: x86-64 Linux (AVX2 supported)
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code (GCC / Clang AVX2 Intrinsics):
; ------------------------------------------------------------------------------
; #include <immintrin.h>
; #include <stdint.h>
; #include <unistd.h>
;
; static const int32_t vector_a[8] = {10, 20, 30, 40, 50, 60, 70, 80};
; static const int32_t vector_b[8] = {1,  2,  3,  4,  5,  6,  7,  8};
; static int32_t vector_c[8];
;
; int main(void) {
;     // 1. Load unaligned 256-bit vectors
;     __m256i va = _mm256_loadu_si256((const __m256i *)vector_a);
;     __m256i vb = _mm256_loadu_si256((const __m256i *)vector_b);
;
;     // 2. Parallel packed 32-bit integer addition (8 lanes at once)
;     __m256i vc = _mm256_add_epi32(va, vb);
;
;     // 3. Store result
;     _mm256_storeu_si256((__m256i *)vector_c, vc);
;     // vector_c is {11, 22, 33, 44, 55, 66, 77, 88}
;
;     _mm256_zeroupper(); // Avoid AVX-to-SSE transition penalties
;     write(STDOUT_FILENO, "[+] AVX2 256-bit SIMD Vector Addition completed successfully!\n", 62);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (AVX2 256-bit SIMD 8-Lane Parallel Execution):
; ------------------------------------------------------------------------------
;   Each YMM register is 256 bits wide = 8 independent 32-bit integer lanes.
;   (Note: XMM0 is the lower 128 bits [lanes 0..3] of YMM0.)
;
;   Memory [vector_a] (32 bytes, unaligned load via vmovdqu):
;   +------+------+------+------+------+------+------+------+
;   |  80  |  70  |  60  |  50  |  40  |  30  |  20  |  10  |  -> YMM0
;   +------+------+------+------+------+------+------+------+
;      +      +      +      +      +      +      +      +     (vpaddd: 8 ALUs
;   +------+------+------+------+------+------+------+------+  in 1 cycle!)
;   |   8  |   7  |   6  |   5  |   4  |   3  |   2  |   1  |  -> YMM1
;   +------+------+------+------+------+------+------+------+
;      |      |      |      |      |      |      |      |
;      v      v      v      v      v      v      v      v
;   +------+------+------+------+------+------+------+------+
;   |  88  |  77  |  66  |  55  |  44  |  33  |  22  |  11  |  -> YMM2
;   +------+------+------+------+------+------+------+------+
;   bits 255..224                                      bits 31..0
;
;   AVX State & Syscall Flow:
;   [vpaddd] -> [vmovdqu store] -> [vzeroupper: clears bits 255..128 of YMM0-15]
;                                       |
;                                       v  (prevents AVX->SSE false-dependency stall)
;   [sys_write (RAX=1)] --syscall--> [Ring-0 Kernel] -> stdout -> [sys_exit (RAX=60)]
; ==============================================================================

section .data
    ; Vector A: 8 32-bit integers (8 * 4 = 32 bytes = 256 bits total)
    vector_a: dd 10, 20, 30, 40, 50, 60, 70, 80

    ; Vector B: 8 32-bit integers (32 bytes)
    vector_b: dd 1,  2,  3,  4,  5,  6,  7,  8

    msg_done: db "[+] AVX2 256-bit SIMD Vector Addition completed successfully!", 10
    len_done: equ $ - msg_done

section .bss
    ; Vector Result: 8 uninitialized 32-bit integers (sum: 11, 22, 33, 44, 55, 66, 77, 88)
    vector_c: resd 8

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Load 256-bit vector A into YMM0 register (unaligned load: vmovdqu)
    ;    CPU issues a 256-bit vector load uop; handles cache-line splits if unaligned.
    ; C equivalent: __m256i va = _mm256_loadu_si256((__m256i*)vector_a);
    ; --------------------------------------------------------------------------
    vmovdqu ymm0, [vector_a]    ; YMM0[255:0] <- 32 bytes from [vector_a] (no 32B alignment fault)

    ; --------------------------------------------------------------------------
    ; 2. Load 256-bit vector B into YMM1 register
    ; C equivalent: __m256i vb = _mm256_loadu_si256((__m256i*)vector_b);
    ; --------------------------------------------------------------------------
    vmovdqu ymm1, [vector_b]    ; YMM1[255:0] <- 32 bytes from [vector_b]

    ; --------------------------------------------------------------------------
    ; 3. Parallel Packed Integer Addition: YMM2 = YMM0 + YMM1
    ;    VEX 3-operand non-destructive encoding: YMM0 and YMM1 are preserved!
    ;    Executes 8 independent 32-bit wrap-around additions (no carry between lanes).
    ; C equivalent: __m256i vc = _mm256_add_epi32(va, vb);
    ; --------------------------------------------------------------------------
    vpaddd  ymm2, ymm0, ymm1    ; YMM2[32i+31:32i] = YMM0[...] + YMM1[...] for i=0..7

    ; --------------------------------------------------------------------------
    ; 4. Store 256-bit result into vector_c
    ; C equivalent: _mm256_storeu_si256((__m256i*)vector_c, vc);
    ; --------------------------------------------------------------------------
    vmovdqu [vector_c], ymm2    ; [vector_c] (32 bytes) <- YMM2[255:0]

    ; 5. Verify first element (10 + 1 = 11) and last element (80 + 8 = 88)
    ;    Writing a 32-bit GPR (eax/ebx) automatically zero-extends to 64 bits (rax/rbx)!
    mov eax, [vector_c]         ; EAX = vector_c[0] = 11; upper 32 bits of RAX zeroed
    mov ebx, [vector_c + 28]    ; EBX = vector_c[7] = 88 (7 * 4 = 28 byte offset); upper RBX zeroed

    ; Print success notification via Linux x86-64 syscall ABI
    ; Kernel reads: RAX=syscall#, RDI=arg1, RSI=arg2, RDX=arg3
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    mov rsi, msg_done           ; RSI = pointer to message buffer
    mov rdx, len_done           ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 transition; kernel clobbers RCX (RIP) & R11 (RFLAGS)

    ; Clean AVX state before exit (avoids AVX-SSE transition penalties)
    ; Zeros bits [255:128] of YMM0..YMM15 and resets XSAVE AVX state to "clean".
    ; C equivalent: _mm256_zeroupper();
    vzeroupper                  ; Prevents ~70-cycle false-dependency stall on legacy SSE instructions

    ; Exit cleanly with status 0
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit code 0; 32-bit xor rdi,rdi / edi,edi zeros RDI)
    syscall                     ; Ring-3 -> Ring-0: process terminates (does not return)
