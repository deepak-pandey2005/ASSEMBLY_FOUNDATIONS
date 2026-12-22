; Kata (05_stack_and_functions): Implement System V ABI add2(rdi=20, rsi=22) -> rax=42
;
; CPU Execution Visual — CALL/RET Stack & SysV Return Register (RAX):
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ _start: EDI=20, ESI=22 ──[call add2]──> [RSP] = return RIP, RSP -= 8    │
;   │                                            │                            │
;   │                                            ▼                            │
;   │                                      add2: [TODO: RAX = RDI + RSI = 42] │
;   │                                            │                            │
;   │                                            ▼  ret (pops RIP, RSP += 8)  │
;   │ _start: EDI <── EAX (42), EAX <── 60, syscall ──> _exit(42)             │
;   └─────────────────────────────────────────────────────────────────────────┘
;
section .text                   ; Executable code section
global _start                   ; Export entry point for ELF linker
_start:
    mov edi, 20                 ; 1st SysV ABI arg = 20 (zeroes RDI[63:32])
    mov esi, 22                 ; 2nd SysV ABI arg = 22 (zeroes RSI[63:32])
    call add2                   ; Push return RIP to stack, RSP -= 8, jump to add2
    mov edi, eax                ; Pass return value (EAX) as exit status in EDI
    mov eax, 60                 ; EAX = 60 (SYS_exit)
    syscall                     ; Ring-3 -> Ring-0 kernel trap: _exit(EDI)
add2:
    ; TODO: return rdi + rsi in rax
    ret                         ; Pop return RIP from [RSP] into RIP, RSP += 8
