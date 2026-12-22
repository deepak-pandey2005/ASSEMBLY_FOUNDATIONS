; Kata Solution (01_fundamentals): Exit with status 42 using sys_exit (60)
;
; CPU Execution Visual — 32-bit Zero-Extension & Ring-3 -> Ring-0 Syscall:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 60  ──> RAX = [0x00000000 | 0x0000003C] (32-bit write zeros    │
;   │                                                   RAX[63:32] implicitly)│
;   │ mov edi, 42  ──> RDI = [0x00000000 | 0x0000002A] (arg0 = exit code 42)  │
;   │ syscall      ──> RCX = RIP, R11 = RFLAGS; CPL 3 -> CPL 0 (sys_exit)     │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text, RX permissions)
global _start                   ; Export _start entry point for ELF linker (ld)
_start:
    mov eax, 60                 ; EAX = 60 (SYS_exit); 32-bit write zero-extends RAX[63:32] = 0
    mov edi, 42                 ; EDI = 42 (arg0); 32-bit write zero-extends RDI[63:32] = 0
    syscall                     ; Trap Ring-3 -> Ring-0 via MSR_LSTAR; kernel terminates process with 42
