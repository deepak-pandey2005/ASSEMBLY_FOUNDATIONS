; ==============================================================================
; tutorials/07_string_and_arrays/strlen_opt.asm
; Optimized AVX2 32-Byte/Cycle strlen() using vpcmpeqb + vpmovmskb + tzcnt
;
; CPU Execution Visual — 256-bit (32-Byte) AVX2 Vectorized String Scanner:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ ymm15 = [ 0x00 | 0x00 | ... (32 zero bytes) ... | 0x00 ] (vpxor zeroed) │
;   │                                                                         │
;   │ .loop (32 bytes per iteration):                                         │
;   │   vmovdqu ymm0, [rdi + rax]   ──> loads 32 bytes into YMM0 (256-bit)    │
;   │   vpcmpeqb ymm0, ymm0, ymm15  ──> 32 parallel byte compares:            │
;   │                                   lane[i] = (byte[i]==0) ? 0xFF : 0x00  │
;   │   vpmovmskb ecx, ymm0         ──> packs MSB of 32 lanes into 32b ECX    │
;   │   test ecx, ecx; jnz .found   ──> any bit set in ECX => '\0' found!     │
;   │                                   else: add rax, 32; jmp .loop          │
;   │                                                                         │
;   │ .found:                                                                 │
;   │   tzcnt ecx, ecx  ──> trailing zero bits = byte offset (0..31) of '\0'  │
;   │   add rax, rcx    ──> RAX = total string length (60)                    │
;   │   vzeroupper      ──> clears upper 128b of YMM0-15 (no AVX-SSE penalty) │
;   └─────────────────────────────────────────────────────────────────────────┘
; ==============================================================================
%include "../../lib/io.inc"     ; Include I/O and exit helper macros

section .data                   ; Initialized read-write data section
    align 32                    ; Align to 32-byte boundary for optimal AVX2 cache-line fetch
    test_str: db "Assembly Foundations Pure x86-64 AVX2 String Length Scanner!", 0
              times 32 db 0             ; 32B guard for safe unaligned YMM load
    msg_ok:   db "[+] [OPT AVX2 strlen] Verified 60-char string length in 2 YMM loads!", 10
    len_ok:   equ $ - msg_ok

section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    lea rdi, [rel test_str]     ; RDI = &test_str[0] (RIP-relative AGU)
    vpxor ymm15, ymm15, ymm15   ; YMM15 = 0x00 * 32 (zero-idiom in AVX2 register renamer)
    xor rax, rax                ; RAX = 0 (32-byte chunk offset accumulator)
.loop:
    vmovdqu ymm0, [rdi + rax]   ; Unaligned 256-bit load: 32 bytes from [RDI + RAX] -> YMM0
    vpcmpeqb ymm0, ymm0, ymm15  ; 32x parallel byte equality vs 0x00 (0xFF if '\0', else 0x00)
    vpmovmskb ecx, ymm0         ; Extract 32 sign bits from YMM0 -> 32-bit mask in ECX
    test ecx, ecx               ; Bitwise AND ECX & ECX (sets ZF=1 if no '\0' in 32B chunk)
    jnz .found                  ; Macro-op fused: branch out if any mask bit is 1 (ZF=0)
    add rax, 32                 ; Advance byte offset by 32 bytes
    jmp .loop                   ; Next 32-byte vector chunk
.found:
    tzcnt ecx, ecx              ; BMI1: ECX = index (0..31) of lowest set bit (first '\0')
    add rax, rcx                ; RAX = chunk_offset + first_null_index = 60
    vzeroupper                  ; Clear YMM[255:128] state to prevent AVX/SSE transition stall

    cmp rax, 60                 ; Verify computed strlen == 60
    jne .fail                   ; Branch to failure exit if mismatch
    WRITE_FD STDOUT, msg_ok, len_ok ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                 ; sys_exit(0)
.fail:
    EXIT_CODE 1                 ; sys_exit(1)
