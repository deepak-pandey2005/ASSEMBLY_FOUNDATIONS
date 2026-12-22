; ==============================================================================
; Kata Solution (41_linux_ptrace_process_tracer): Practice kata for 41_linux_ptrace_process_tracer: return exit code 42 via sys_exit (60)
; ==============================================================================
;
; CPU EXECUTION VISUAL: REGISTER DATAFLOW & SYSCALL RING-3 -> RING-0 TRANSITION
; ------------------------------------------------------------------------------
;   Instruction       Register State (64-bit)         RFLAGS / Pipeline Effect
;   ┌───────────────┬───────────────────────────────┬──────────────────────────┐
;   │ mov eax, 60   │ RAX = 0x00000000_0000003C (60)│ RFLAGS unchanged; 32-bit │
;   │               │ (upper 32 bits zero-extended) │ write breaks false deps  │
;   ├───────────────┼───────────────────────────────┼──────────────────────────┤
;   │ mov edi, 42   │ RDI = 0x00000000_0000002A (42)│ RFLAGS unchanged; arg1   │
;   │               │ (exit status for sys_exit)    │ for Linux x86-64 ABI     │
;   ├───────────────┼───────────────────────────────┼──────────────────────────┤
;   │ syscall       │ RCX <- RIP, R11 <- RFLAGS     │ Ring 3 -> Ring 0 trap via│
;   │               │ Kernel executes sys_exit(42)  │ MSR_LSTAR; never returns │
;   └───────────────┴───────────────────────────────┴──────────────────────────┘
; ==============================================================================

section .text                   ; ELF executable code section (mapped Read+Execute)
global _start                   ; Export `_start` symbol so `ld` sets ELF e_entry here
_start:                         ; Program entry point jumped to by Linux ELF loader
        mov eax, 60             ; RAX = 60 (SYS_EXIT); 32-bit write zero-extends bits 63..32 & saves 1-byte REX
    mov edi, 42                 ; RDI = 42 (exit status arg1); 32-bit write zero-extends bits 63..32
    syscall                     ; Enter Ring-0 kernel at MSR_LSTAR; RCX<-RIP, R11<-RFLAGS; process exits with 42
