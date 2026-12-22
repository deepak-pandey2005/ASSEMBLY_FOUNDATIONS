; Standardized Unoptimized Variant (37_kernel_hardware_performance_counters)
;
; CPU PIPELINE — O(N) SCALAR ACCUMULATION LOOP:
;   ┌───────────────────────────────────────────────────────────────────┐
;   │ Init: RAX = 0 (accumulator), RCX = 100,000 (loop counter)         │
;   │                                                                   │
;   │   .lp: add rax, rcx   ──> RAX += RCX (data dependency on RAX)     │
;   │        dec rcx        ──> RCX -= 1; updates ZF (preserves CF)     │
;   │        jnz .lp        ──> Macro-fused with dec rcx on x86-64!     │
;   │             │             100,000 taken branches + 1 mispredict   │
;   │             └──(ZF==0)──> loops back to .lp                       │
;   │   (ZF==1) -> EXIT_CODE 0 -> sys_exit(0) Ring-3 -> Ring-0 trap     │
;   └───────────────────────────────────────────────────────────────────┘
;
%include "../../lib/io.inc"                 ; Pull in SYS_EXIT and EXIT_CODE macro
section .text                               ; Executable code segment (RX)
global _start                               ; Export entry symbol to ELF linker
_start:
    mov rax, 0                              ; RAX = 0 (64-bit accumulator; 7-byte encoding)
    mov rcx, 100000                         ; RCX = 100000 (loop counter, decremented to 0)
.lp: add rax, rcx                           ; RAX += RCX; updates CF/PF/AF/ZF/SF/OF
    dec rcx                                 ; RCX -= 1; updates ZF/SF/OF/PF/AF (CF unchanged)
    jnz .lp                                 ; Branch if ZF==0 (macro-fused with dec on Intel/AMD)
    EXIT_CODE 0                             ; Expand macro: mov eax,60 / mov edi,0 / syscall
