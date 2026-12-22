; Kata (07_string_and_arrays): Compute strlen('Assembly') = 8 using scasb or loop
;
; CPU Execution Visual — RIP-Relative Pointer & Byte Scan:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ lea rdi, [rel s] ──> RDI = &s[0] ("Assembly\0" via RIP-relative AGU)    │
;   │        │                                                                │
;   │        ▼  [TODO: scan bytes until '\0', return count 8 in EAX]          │
;   │ mov edi, eax     ──> RDI = 8  (32-bit write zeroes RDI[63:32])          │
;   │ mov eax, 60      ──> RAX = 60 (SYS_exit)                                │
;   │ syscall          ──> Ring-3 -> Ring-0: _exit(8)                         │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .data                   ; Initialized read-write data section
s: db 'Assembly', 0             ; 9 bytes: 'A','s','s','e','m','b','l','y',0x00
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    lea rdi, [rel s]            ; RDI = RIP + offset(s) (PIC-safe pointer via AGU)
    ; TODO: compute length in eax
    mov edi, eax                ; Copy length from EAX -> EDI (1st syscall arg)
    mov eax, 60                 ; EAX = 60 (SYS_exit; zeroes RAX[63:32])
    syscall                     ; Ring-3 -> Ring-0 kernel trap: _exit(RDI)
