; ==============================================================================
; Standardized Unoptimized Variant (41_linux_ptrace_process_tracer)
; ==============================================================================
;
; CPU EXECUTION VISUAL: O(N) LOOP-CARRIED DEPENDENCY & BRANCH PIPELINE
; ------------------------------------------------------------------------------
;   Computes sum(1..100000) via 100,000 serial iterations (~300,000 uops):
;
;   Init:  RAX = 0 (accumulator), RCX = 100,000 (down-counter)
;            │
;            ▼
;   ┌─► .lp: add rax, rcx   ──► RAX += RCX (1-cycle loop-carried dep on RAX)
;   │        dec rcx        ──► RCX -= 1   (updates ZF/SF/OF/AF/PF; preserves CF)
;   │        jnz .lp        ──► Macro-op fuses with `dec` on x86-64;
;   └─────── (ZF == 0)          Branch predictor predicts TAKEN 99,999 times,
;                               then 1x misprediction flush when RCX hits 0!
;            │ (ZF == 1, RCX == 0)
;            ▼
;       EXIT_CODE 0         ──► EAX=60, EDI=0 -> syscall (Ring 3 -> Ring 0 exit)
; ==============================================================================

%include "../../lib/io.inc"     ; Import shared zero-libc syscall macros (EXIT_CODE, SYS_EXIT)
section .text                   ; ELF executable code section (Read+Execute)
global _start                   ; Export entry point symbol for the linker (`ld`)
_start:                         ; Process entry point
    mov rax, 0                  ; Zero 64-bit accumulator RAX (7-byte encoding; unopt vs 2-byte `xor eax, eax`)
    mov rcx, 100000             ; Initialize 64-bit loop counter RCX = 100,000 (RFLAGS unchanged)
.lp: add rax, rcx               ; Accumulate: RAX <- RAX + RCX; updates CF, OF, SF, ZF, AF, PF
    dec rcx                     ; Decrement counter: RCX <- RCX - 1; sets ZF=1 when RCX==0 (CF preserved)
    jnz .lp                     ; Branch back to `.lp` if RFLAGS.ZF == 0 (macro-fused with `dec rcx`)
    EXIT_CODE 0                 ; Macro expands to: mov eax, 60; mov edi, 0; syscall (Ring-3 -> Ring-0 exit)
