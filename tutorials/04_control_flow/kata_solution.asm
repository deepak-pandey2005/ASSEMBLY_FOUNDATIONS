; Kata Solution (04_control_flow): Sum 1..9 (= 45) - 3 = 42 in a loop
;
; CPU Execution Visual — Countdown Loop & Macro-Op Fusion:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ xor eax, eax ──> EAX = 0 (zeroing idiom; breaks dependency chain)       │
;   │ mov ecx, 9   ──> ECX = 9 (loop counter)                                 │
;   │ .l: add eax, ecx  ──> EAX += ECX (9+8+...+1 = 45)                       │
;   │     dec ecx       ──> ECX -= 1; sets ZF=1 when ECX == 0                 │
;   │     jnz .l        ──> Macro-fused with `dec ecx`; loops 9 times         │
;   │ sub eax, 3   ──> EAX = 45 - 3 = 42                                      │
;   │ mov edi, eax ──> RDI = 42 (arg0, zero-extended)                         │
;   │ mov eax, 60  ──> RAX = 60 (SYS_exit)                                    │
;   │ syscall      ──> Ring-3 -> Ring-0 kernel trap: _exit(42)                │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    xor eax, eax                ; EAX = 0 (zeroes RAX[63:0], sets ZF=1, clears CF/OF)
    mov ecx, 9                  ; ECX = 9 (zeroes RCX[63:32]; loop counter)
.l:
    add eax, ecx                ; EAX += ECX; updates RFLAGS (CF, PF, AF, ZF, SF, OF)
    dec ecx                     ; ECX -= 1; updates ZF, SF, OF, AF, PF (CF intact)
    jnz .l                      ; Branch to .l if ZF == 0 (macro-fused with dec ecx)
    sub eax, 3                  ; EAX = 45 - 3 = 42; updates RFLAGS
    mov edi, eax                ; EDI = 42 (arg0); zero-extends RDI[63:32] = 0
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 trap: process exits with status 42
