; Kata Solution (05_stack_and_functions): Implement System V ABI add2(rdi=20, rsi=22) -> rax=42
;
; CPU Execution Visual — CALL/RET Stack & AGU LEA Addition:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ _start: EDI=20, ESI=22 ──[call add2]──> [RSP] = return RIP, RSP -= 8    │
;   │                                            │                            │
;   │                                            ▼                            │
;   │                                      add2: lea eax, [rdi + rsi]         │
;   │                                            (AGU computes 20+22=42->EAX) │
;   │                                            │                            │
;   │                                            ▼  ret (pops RIP, RSP += 8)  │
;   │ _start: EDI <── EAX (42), EAX <── 60, syscall ──> Ring-3->Ring-0 exit   │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section (.text)
global _start                   ; Export ELF entry point
_start:
    mov edi, 20                 ; 1st SysV ABI arg = 20 (zero-extends RDI[63:32])
    mov esi, 22                 ; 2nd SysV ABI arg = 22 (zero-extends RSI[63:32])
    call add2                   ; Push return RIP onto stack (RSP -= 8), jump to add2
    mov edi, eax                ; Pass return value (EAX=42) as arg0 in EDI
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 trap: kernel terminates with 42
add2:
    lea eax, [rdi + rsi]        ; AGU computes 32-bit RDI+RSI=42 -> EAX (zeroes RAX[63:32], RFLAGS intact)
    ret                         ; Pop return RIP from [RSP] into RIP, RSP += 8
