; Standardized Optimized Variant (37_kernel_hardware_performance_counters) — O(1) closed-form + 32-bit zero-ext
;
; CPU DATAFLOW — O(1) CLOSED-FORM GAUSS SUM vs O(N) SCALAR LOOP:
;   ┌───────────────────────────────────────────────────────────────────┐
;   │ Unoptimized O(N): 100,000 loop iterations (~300,000+ uops)        │
;   │ Optimized   O(1): 4 instructions, 0 branches:                     │
;   │                                                                   │
;   │   mov eax, 100000     ──> RAX = 100,000 (upper 32 bits zeroed)    │
;   │   lea rcx, [rax + 1]  ──> RCX = 100,001 (AGU math, RFLAGS intact) │
;   │   imul rax, rcx       ──> RAX = 10,000,100,000 (64-bit product)   │
;   │   shr rax, 1          ──> RAX = 5,000,050,000 (CF = old bit 0)    │
;   │   EXIT_CODE 0         ──> sys_exit(0) Ring-3 -> Ring-0 trap       │
;   └───────────────────────────────────────────────────────────────────┘
;
%include "../../lib/io.inc"                 ; Pull in SYS_EXIT and EXIT_CODE macro
section .text                               ; Executable code segment (RX)
global _start                               ; Export entry symbol to ELF linker
_start:
    mov eax, 100000                         ; RAX = N = 100000 (32-bit write zero-extends RAX)
    lea rcx, [rax + 1]                      ; RCX = N + 1 via AGU (does not modify RFLAGS)
    imul rax, rcx                           ; RAX = N * (N + 1); updates CF/OF on signed overflow
    shr rax, 1                              ; RAX = N*(N+1)/2 (logical shift right; updates CF/ZF/SF)
    EXIT_CODE 0                             ; Expand macro: mov eax,60 / mov edi,0 / syscall
