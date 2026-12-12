; Kata (05_stack_and_functions): Implement System V ABI add2(rdi=20, rsi=22) -> rax=42
section .text
global _start
_start:
    mov edi, 20
    mov esi, 22
    call add2
    mov edi, eax
    mov eax, 60
    syscall
add2:
    ; TODO: return rdi + rsi in rax
    ret
