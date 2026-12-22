; Standardized Unoptimized Variant (02_registers_and_memory)
;
; CPU Execution Visual — Scalar Loop Baseline (Register Dependency Chain):
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ RAX = 0, RCX = 100,000                                                  │
;   │ .lp: add rax, rcx  ──> RAX accumulates sum; 1-cycle loop-carried dep    │
;   │      dec rcx       ──> RCX -= 1; updates ZF/SF/OF/AF/PF                 │
;   │      jnz .lp       ──> Macro-fused with dec; loops 100,000 times        │
;   │ EXIT_CODE 0        ──> Ring-3 -> Ring-0 sys_exit(0)                     │
;   └─────────────────────────────────────────────────────────────────────────┘
;
%include "../../lib/io.inc"     ; Include EXIT_CODE macro & I/O helpers
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov rax, 0                  ; RAX = 0 (64-bit immediate mov; 7-byte encoding)
    mov rcx, 100000             ; RCX = 100,000 (loop counter)
.lp: add rax, rcx               ; RAX += RCX; updates RFLAGS (CF, PF, AF, ZF, SF, OF)
    dec rcx                     ; RCX -= 1; updates ZF, SF, OF, AF, PF (CF unchanged)
    jnz .lp                     ; Jump to .lp if ZF == 0 (macro-fused with dec rcx)
    EXIT_CODE 0                 ; Expand macro: mov rax, 60 / mov rdi, 0 / syscall (exit 0)
