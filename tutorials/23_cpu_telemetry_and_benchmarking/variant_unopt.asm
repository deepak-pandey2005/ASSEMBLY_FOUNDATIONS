; Standardized Unoptimized Variant (23_cpu_telemetry_and_benchmarking)
;
; CPU Execution Visual (O(N) Scalar Loop Pipeline — 100,000 Iterations):
; ┌──────────────────┐   ┌──────────────────┐
; │ mov rax, 0       │   │ mov rcx, 100000  │   (7B REX.W immediate loads)
; │ RAX = 0 (sum)    │   │ RCX = 100,000    │
; └────────┬─────────┘   └────────┬─────────┘
;          │                      │
;          v                      v
; ┌─────────────────────────────────────────┐
; │ .lp: add rax, rcx   (RAX += RCX)        │<──┐
; │      dec rcx        (RCX -= 1, sets ZF) │   │ 99,999 taken branches
; │      jnz .lp        (macro-fused w/ dec)│───┘ (1 exit mispredict)
; └────────────────────┬────────────────────┘
;                      │ RCX == 0 (ZF == 1): RAX = 5,000,050,000
;                      v
;                 EXIT_CODE 0  (Ring 3 -> Ring 0 sys_exit(0))
%include "../../lib/io.inc"                 ; Include shared I/O & EXIT_CODE syscall macros
section .text                               ; Executable code segment
global _start                               ; Export _start for ELF linker entry point
_start:                                     ; Program entry point in 64-bit Ring 3
    mov rax, 0                              ; Zero 64-bit accumulator (7B REX.W imm vs 2B xor eax, eax)
    mov rcx, 100000                         ; Loop counter RCX = 100,000 (100k iterations)
.lp: add rax, rcx                           ; RAX += RCX; updates CF/OF/SF/ZF/AF/PF on every iteration
    dec rcx                                 ; RCX -= 1; updates ZF/SF/OF/AF/PF (preserves CF)
    jnz .lp                                 ; Branch to .lp if ZF == 0 (macro-op fused with dec rcx)
    EXIT_CODE 0                             ; Expand macro: mov eax, 60; mov edi, 0; syscall (sys_exit(0))
