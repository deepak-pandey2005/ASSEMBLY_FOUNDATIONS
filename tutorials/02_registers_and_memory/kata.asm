; Kata (02_registers_and_memory): Zero-extend 32-bit write to 64-bit RAX (0x12345678)
;
; CPU Execution Visual — 32-bit Sub-Register Write Zero-Extension Rule:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov rax, 0xFFFFFFFF00000000 ──> RAX = [ 0xFFFFFFFF | 0x00000000 ]       │
;   │                                          upper 32     lower 32          │
;   │ (TODO: mov eax, 0x2A)       ──> RAX = [ 0x00000000 | 0x0000002A ]       │
;   │                                          ^-- hardware auto-zeroes!      │
;   │ mov rdi, rax                ──> RDI = 0x2A (42)                         │
;   │ mov eax, 60                 ──> RAX = 60 (upper 32 bits zeroed)         │
;   │ syscall                     ──> Ring-3 -> Ring-0 sys_exit(42)           │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section
global _start                   ; Export entry point for linker
_start:
    mov rax, 0xFFFFFFFF00000000 ; Set upper 32 bits of RAX to all-1s (test pattern)
    ; TODO: write 0x2A into eax (clears upper 32 bits!)
    mov rdi, rax                ; Copy 64-bit RAX into RDI (1st syscall arg = exit code)
    mov eax, 60                 ; EAX = 60 (SYS_exit); 32-bit write zeroes RAX[63:32]
    syscall                     ; Ring-3 -> Ring-0 kernel trap: exit(RDI)
