; Kata Solution (02_registers_and_memory): Zero-extend 32-bit write to 64-bit RAX (0x12345678)
;
; CPU Execution Visual — 32-bit Sub-Register Write Zero-Extension Rule:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov rax, 0xFFFFFFFF00000000 ──> RAX = [ 0xFFFFFFFF | 0x00000000 ]       │
;   │ mov eax, 42                 ──> RAX = [ 0x00000000 | 0x0000002A ]       │
;   │                                         ^-- 32-bit write clears [63:32] │
;   │ mov edi, eax                ──> RDI = [ 0x00000000 | 0x0000002A ] (42)  │
;   │ mov eax, 60                 ──> RAX = 60 (SYS_exit)                     │
;   │ syscall                     ──> Ring-3 -> Ring-0 sys_exit(42)           │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov rax, 0xFFFFFFFF00000000 ; Load 64-bit pattern: RAX[63:32] = 0xFFFFFFFF, RAX[31:0] = 0
    mov eax, 42                 ; Write 32-bit EAX = 42; x86-64 hardware auto-zeros RAX[63:32]
    mov edi, eax                ; Copy EAX -> EDI (zero-extends RDI[63:32] = 0; arg0 = 42)
    mov eax, 60                 ; EAX = 60 (SYS_exit); RAX[63:32] = 0
    syscall                     ; Ring-3 -> Ring-0 trap: kernel terminates process with exit code 42
