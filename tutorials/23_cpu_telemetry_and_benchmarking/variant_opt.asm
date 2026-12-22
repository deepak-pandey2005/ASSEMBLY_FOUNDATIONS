; Standardized Optimized Variant (23_cpu_telemetry_and_benchmarking) — O(1) closed-form + 32-bit zero-ext
;
; CPU Execution Visual (O(1) Gauss Closed-Form Pipeline, 4 Instructions, 0 Branches):
; ┌──────────────────────┐   ┌───────────────────────┐   ┌──────────────────────┐   ┌─────────────┐
; │ mov eax, 100000      │──>│ lea rcx, [rax + 1]    │──>│ imul rax, rcx        │──>│ shr rax, 1  │
; │ RAX = 100,000        │   │ AGU computes 100,001  │   │ 64-bit signed mul:   │   │ Divide by 2 │
; │ RAX[63:32]=0 (5B op) │   │ RFLAGS untouched!     │   │ RAX = 10,000,100,000 │   │ 5000050000  │
; └──────────────────────┘   └───────────────────────┘   └──────────────────────┘   └──────┬──────┘
;                                                                                          v
;                                                                                    EXIT_CODE 0
%include "../../lib/io.inc"                 ; Include shared I/O & EXIT_CODE syscall macros
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    mov eax, 100000                         ; N = 100,000 in EAX; 32-bit write zero-extends RAX[63:32] (5B)
    lea rcx, [rax + 1]                      ; RCX = N + 1 (100,001) via AGU; leaves RFLAGS completely intact
    imul rax, rcx                           ; RAX = N * (N + 1) = 10,000,100,000; updates CF/OF
    shr rax, 1                              ; RAX = N*(N+1)/2 = 5,000,050,000 via logical right shift by 1
    EXIT_CODE 0                             ; Expand macro: mov eax, 60; mov edi, 0; syscall (sys_exit(0))
