; Kata Solution (07_string_and_arrays): Compute strlen('Assembly') = 8 using scasb or loop
;
; CPU Execution Visual — SIB Byte Scan Loop & Zero-Extension:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ RDI = &s[0] ("Assembly\0"), EAX = 0 (index & length counter)            │
;   │ .l: cmp byte [rdi + rax], 0  ──> L1d 1-byte load + ZF update            │
;   │     ├─ ZF == 1 ('\0' found): je .d                                      │
;   │     └─ ZF == 0: inc eax; jmp .l (loops 8 times: 'A'..'y')               │
;   │ .d: EDI = EAX (8), EAX = 60 (SYS_exit), syscall ──> _exit(8)            │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .data                   ; Initialized read-write data section
s: db 'Assembly', 0             ; 9 bytes: 'A','s','s','e','m','b','l','y',0x00
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    lea rdi, [rel s]            ; RDI = RIP + offset(s) (PIC-safe string base via AGU)
    xor eax, eax                ; EAX = 0 (zeroes RAX[63:0]; byte index & strlen accumulator)
.l: cmp byte [rdi + rax], 0     ; Compare s[RAX] against 0x00 ('\0'); sets ZF=1 on null
    je .d                       ; Branch to .d if ZF == 1 (macro-fused with cmp)
    inc eax                     ; EAX += 1 (zeroes RAX[63:32], updates ZF/SF/OF/AF/PF)
    jmp .l                      ; Unconditional jump back to scan next byte
.d: mov edi, eax                ; EDI = EAX (8); zeroes RDI[63:32] (arg0 = exit code)
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(8)
