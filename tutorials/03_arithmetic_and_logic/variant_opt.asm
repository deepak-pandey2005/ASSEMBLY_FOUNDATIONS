; Standardized Optimized Variant (03_arithmetic_and_logic) — O(1) closed-form + 32-bit zero-ext
;
; CPU Execution Visual — O(1) Arithmetic Pipeline (AGU + Multiplier + Shifter):
;
;   mov eax, 100000  -->  RAX = 100000 (32-bit write auto-zeroes RAX[63:32])
;          |
;          +---> lea rcx, [rax + 1]  -->  RCX = 100001 (AGU, RFLAGS untouched)
;          |
;          v
;   imul rax, rcx    -->  RAX = 10,000,100,000 (64-bit signed multiply)
;          |
;          v
;   shr rax, 1       -->  RAX = 5,000,050,000  (unsigned shift right = /2, CF=0)
;          |
;          v
;   EXIT_CODE 0      -->  sys_exit(0)
;
%include "../../lib/io.inc"     ; Include I/O and exit helper macros
section .text                   ; Executable code section
global _start                   ; Export entry point for linker
_start:
    mov eax, 100000             ; EAX = 100000 (zero-extends RAX[63:32] to 0)
    lea rcx, [rax + 1]          ; RCX = RAX + 1 = 100001 via AGU (no RFLAGS modification)
    imul rax, rcx               ; RAX = 100000 * 100001 = 10,000,100,000; updates CF/OF
    shr rax, 1                  ; RAX >>= 1 = 5,000,050,000; updates CF/ZF/SF/PF
    EXIT_CODE 0                 ; Invoke sys_exit(0) macro -> Ring-3 to Ring-0 termination
