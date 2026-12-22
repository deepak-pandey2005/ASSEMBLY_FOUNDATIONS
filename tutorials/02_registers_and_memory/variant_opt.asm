; Standardized Optimized Variant (02_registers_and_memory) — O(1) closed-form + 32-bit zero-ext
;
; CPU Execution Visual — Register-Only Closed-Form Pipeline (Zero Memory Traffic):
;
;   mov eax, 100000  -->  RAX = [ 0x00000000 | 0x000186A0 ] (32-bit write zeroes upper 32)
;          |
;          +---> lea rcx, [rax + 1]  -->  RCX = 100001 (AGU computes N+1, RFLAGS untouched)
;          |
;          v
;   imul rax, rcx    -->  RAX = 10,000,100,000 (64-bit integer multiplier)
;          |
;          v
;   shr rax, 1       -->  RAX = 5,000,050,000  (1-bit right shift = /2, CF = bit 0)
;          |
;          v
;   EXIT_CODE 0      -->  sys_exit(0)
;
%include "../../lib/io.inc"     ; Include I/O and exit macro library
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    mov eax, 100000             ; EAX = 100000 (zero-extends RAX; 5-byte encoding vs 7-byte mov rax)
    lea rcx, [rax + 1]          ; RCX = RAX + 1 = 100001 via AGU (no memory read, RFLAGS unchanged)
    imul rax, rcx               ; RAX = RAX * RCX = 10,000,100,000; updates CF/OF
    shr rax, 1                  ; RAX >>= 1 = 5,000,050,000; updates CF/ZF/SF/PF
    EXIT_CODE 0                 ; Expand sys_exit(0) -> Ring-3 to Ring-0 termination
