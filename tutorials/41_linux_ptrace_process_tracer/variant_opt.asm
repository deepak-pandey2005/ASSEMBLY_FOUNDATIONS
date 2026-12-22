; ==============================================================================
; Standardized Optimized Variant (41_linux_ptrace_process_tracer) — O(1) closed-form + 32-bit zero-ext
; ==============================================================================
;
; CPU EXECUTION VISUAL: O(1) CLOSED-FORM GAUSS SUMMATION PIPELINE
; ------------------------------------------------------------------------------
;   Computes sum(1..100000) = N*(N+1)/2 = 5,000,050,000 (0x00000001_2A06B550)
;   in 4 branchless instructions (O(1) time) vs 100,000 loop iterations:
;
;   ┌──────────────────┬─────────────────────────────┬─────────────────────────┐
;   │ Instruction      │ Register / Dataflow         │ Execution Unit & Flags  │
;   ├──────────────────┼─────────────────────────────┼─────────────────────────┤
;   │ mov eax, 100000  │ RAX = 0x00000000_000186A0   │ ALU/Rename; zero-extends│
;   │                  │ (N = 100,000)               │ upper 32 bits; no flags │
;   ├──────────────────┼─────────────────────────────┼─────────────────────────┤
;   │ lea rcx, [rax+1] │ RCX = 0x00000000_000186A1   │ AGU computes RAX+1;     │
;   │                  │ (N + 1 = 100,001)           │ RFLAGS untouched        │
;   ├──────────────────┼─────────────────────────────┼─────────────────────────┤
;   │ imul rax, rcx    │ RAX = 100,000 * 100,001     │ 64-bit integer multiplier│
;   │                  │     = 10,000,100,000        │ (~3 cyc); sets CF, OF   │
;   ├──────────────────┼─────────────────────────────┼─────────────────────────┤
;   │ shr rax, 1       │ RAX = 10,000,100,000 >> 1   │ Barrel shifter (/2);    │
;   │                  │     = 5,000,050,000         │ sets CF, ZF, SF, PF     │
;   ├──────────────────┼─────────────────────────────┼─────────────────────────┤
;   │ EXIT_CODE 0      │ EAX=60, EDI=0 -> syscall    │ Ring-3 -> Ring-0 exit(0)│
;   └──────────────────┴─────────────────────────────┴─────────────────────────┘
; ==============================================================================

%include "../../lib/io.inc"     ; Import shared zero-libc syscall macros (EXIT_CODE, SYS_EXIT)
section .text                   ; ELF executable code section (Read+Execute)
global _start                   ; Export entry point symbol for the linker (`ld`)
_start:                         ; Process entry point
    mov eax, 100000             ; Load N=100000 into EAX; 32-bit write zero-extends upper 32 bits of RAX
    lea rcx, [rax + 1]          ; Compute N+1 into RCX using Address Generation Unit (AGU); preserves RFLAGS
    imul rax, rcx               ; Signed 64-bit multiply: RAX <- RAX * RCX (10,000,100,000); updates CF/OF
    shr rax, 1                  ; Logical shift right by 1 (unsigned / 2): RAX <- 5,000,050,000; updates CF/ZF/SF/PF
    EXIT_CODE 0                 ; Macro expands to: mov eax, 60; mov edi, 0; syscall (Ring-3 -> Ring-0 exit)
