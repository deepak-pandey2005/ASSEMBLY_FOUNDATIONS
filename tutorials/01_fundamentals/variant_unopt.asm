; Standardized Unoptimized Variant (01_fundamentals)
;
; CPU Execution Visual — Scalar Dependent Loop vs Direct Formula:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ Unoptimized Loop (100,000 iterations, serial data dependency on RAX):   │
;   │   RAX = 0, RCX = 100,000                                                │
;   │   .lp: RAX += RCX  ──>  dec RCX (ZF=0?)  ──>  jnz .lp (macro-fused!)    │
;   │        (1-cycle ALU latency chain on RAX; ~100k cycles total)           │
;   │   EXIT_CODE 0      ──>  syscall sys_exit(0) (Ring-3 -> Ring-0)          │
;   └─────────────────────────────────────────────────────────────────────────┘
;
%include "../../lib/io.inc"     ; Include EXIT_CODE macro & I/O helpers
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov rax, 0                  ; RAX = 0 (64-bit immediate mov; slower/larger encoding than xor eax, eax)
    mov rcx, 100000             ; RCX = 100,000 (64-bit loop counter)
.lp: add rax, rcx               ; RAX += RCX; updates RFLAGS (CF, PF, AF, ZF, SF, OF); serial dependency on RAX
    dec rcx                     ; RCX -= 1; updates ZF, SF, OF, AF, PF (preserves CF)
    jnz .lp                     ; Branch if ZF == 0; macro-op fuses with `dec rcx` on modern x86-64
    EXIT_CODE 0                 ; Expand macro: mov rax, 60 / mov rdi, 0 / syscall (Ring-3 -> Ring-0 exit)
