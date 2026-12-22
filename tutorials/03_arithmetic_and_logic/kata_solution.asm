; Kata Solution (03_arithmetic_and_logic): Compute (15 * 3) - 3 = 42 using IMUL and SUB
;
; CPU Execution Visual — 32-bit ALU Pipeline & Zero-Extension:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 15    ──> RAX = [ 0x00000000 | 0x0000000F ] (15)               │
;   │ imul eax, 3    ──> RAX = [ 0x00000000 | 0x0000002D ] (45), CF=0, OF=0   │
;   │ sub eax, 3     ──> RAX = [ 0x00000000 | 0x0000002A ] (42), ZF=0, CF=0   │
;   │ mov edi, eax   ──> RDI = [ 0x00000000 | 0x0000002A ] (arg0 = 42)        │
;   │ mov eax, 60    ──> RAX = 60 (SYS_exit)                                  │
;   │ syscall        ──> Ring-3 -> Ring-0 kernel trap: _exit(42)              │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov eax, 15                 ; EAX = 15; 32-bit write zeroes RAX[63:32]
    imul eax, 3                 ; EAX = 15 * 3 = 45 (32-bit signed mul; updates CF/OF)
    sub eax, 3                  ; EAX = 45 - 3 = 42 (updates ZF/SF/CF/OF/AF/PF)
    mov edi, eax                ; EDI = 42 (arg0); zero-extends RDI[63:32] = 0
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 trap: process exits with status 42
