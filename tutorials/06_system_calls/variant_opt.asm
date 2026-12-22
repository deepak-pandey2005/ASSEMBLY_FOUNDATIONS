; Standardized Optimized Variant (06_system_calls) — O(1) closed-form + 32-bit zero-ext
;
; CPU Execution Visual — Zero-Syscall-Loop Closed-Form Pipeline:
;   Avoids repeated Ring-3 <-> Ring-0 syscalls; computes sum(1..100000) in registers:
;
;   mov eax, 100000  -->  RAX = 100000 (32-bit write zeroes RAX[63:32])
;          |
;          +---> lea rcx, [rax + 1]  -->  RCX = 100001 (AGU, RFLAGS untouched)
;          |
;          v
;   imul rax, rcx    -->  RAX = 10,000,100,000 (64-bit signed multiply)
;          |
;          v
;   shr rax, 1       -->  RAX = 5,000,050,000 (divide by 2)
;          |
;          v
;   EXIT_CODE 0      -->  single sys_exit(0) syscall to Ring-0
;
%include "../../lib/io.inc"     ; Include I/O and exit helper macros
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    mov eax, 100000             ; EAX = 100000 (zero-extends RAX[63:32])
    lea rcx, [rax + 1]          ; RCX = RAX + 1 = 100001 via AGU (no RFLAGS change)
    imul rax, rcx               ; RAX = 10,000,100,000 (64-bit signed multiply)
    shr rax, 1                  ; RAX >>= 1 = 5,000,050,000
    EXIT_CODE 0                 ; Expand sys_exit(0) -> Ring-3 to Ring-0 termination
