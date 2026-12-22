; Kata (03_arithmetic_and_logic): Compute (15 * 3) - 3 = 42 using IMUL and SUB
;
; CPU Execution Visual — 32-bit Arithmetic Dataflow:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ mov eax, 15  ──> EAX = 15  (RAX[63:32] zeroed)                          │
;   │       │                                                                 │
;   │       ▼  [TODO: imul eax, 3 -> EAX = 45; sub eax, 3 -> EAX = 42]        │
;   │       │                                                                 │
;   │ mov edi, eax ──> RDI = 42  (32-bit write zero-extends RDI[63:32])       │
;   │ mov eax, 60  ──> RAX = 60  (SYS_exit)                                   │
;   │ syscall      ──> Ring-3 -> Ring-0: _exit(42)                            │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    mov eax, 15                 ; EAX = 15 (zero-extends RAX[63:32] to 0)
    ; TODO: multiply eax by 3, subtract 3
    mov edi, eax                ; Copy EAX -> EDI (1st syscall arg, zero-extends RDI)
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: exit(RDI)
