; Standardized Optimized Variant (01_fundamentals) — O(1) closed-form + 32-bit zero-ext
;
; CPU Execution Visual — Closed-Form Arithmetic Pipeline (N = 100000):
;   Computes sum(1..N) = N * (N + 1) / 2 in O(1) without a loop or branch.
;
;   mov eax, 100000  -->  RAX = 100000  (32-bit write zero-extends upper 32 bits)
;          |
;          +---> lea rcx, [rax + 1]  -->  RCX = 100001  (AGU computes N+1; RFLAGS untouched)
;          |
;          v
;   imul rax, rcx    -->  RAX = 100000 * 100001 = 10,000,100,000  (64-bit signed mul)
;          |
;          v
;   shr rax, 1       -->  RAX = 5,000,050,000  (unsigned shift right by 1 = /2; CF = old bit 0)
;          |
;          v
;   EXIT_CODE 0      -->  macro expands to sys_exit(0)
;
%include "../../lib/io.inc"     ; Include I/O and exit helper macros
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    mov eax, 100000             ; EAX = 100000 (auto zero-extends RAX[63:32] to 0; saves 1 REX byte)
    lea rcx, [rax + 1]          ; RCX = RAX + 1 = 100001 via Address Generation Unit (no RFLAGS write)
    imul rax, rcx               ; RAX = RAX * RCX = 10,000,100,000; updates CF/OF if overflow
    shr rax, 1                  ; RAX >>= 1 (5,000,050,000); fast divide-by-2, updates CF/ZF/SF/PF
    EXIT_CODE 0                 ; Invoke sys_exit(0) macro -> Ring-3 to Ring-0 termination
