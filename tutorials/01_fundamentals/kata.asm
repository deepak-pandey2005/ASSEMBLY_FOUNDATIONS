; Kata (01_fundamentals): Exit with status 42 using sys_exit (60)
;
; CPU Execution Visual — 32-bit Zero-Extension & Syscall Exit:
;
;   ┌────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 60   ──> RAX = [ 0x00000000 | 0x0000003C ] (upper 32b=0)  │
;   │ (TODO: RDI)   ──> RDI = [ 0x00000000 | 0x0000002A ] (exit code 42) │
;   │ syscall       ──> Ring-3 -> Ring-0 (MSR_LSTAR) -> sys_exit(42)     │
;   └────────────────────────────────────────────────────────────────────┘
;   Process exits with status 42 (check via `echo $?`).
;
section .text                   ; Executable code section
global _start                   ; Entry point symbol for ELF linker
_start:
    mov eax, 60                 ; EAX = 60 (SYS_exit); 32-bit write zero-extends RAX[63:32] = 0
    ; TODO: set rdi = 42
    syscall                     ; Trap to Ring-0 kernel; reads RAX (60) and RDI (exit code)
