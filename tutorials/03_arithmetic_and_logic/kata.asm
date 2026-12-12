; Kata (03_arithmetic_and_logic): Compute (15 * 3) - 3 = 42 using IMUL and SUB
section .text
global _start
_start:
    mov eax, 15
    ; TODO: multiply eax by 3, subtract 3
    mov edi, eax
    mov eax, 60
    syscall
