; Kata Solution (03_arithmetic_and_logic): Compute (15 * 3) - 3 = 42 using IMUL and SUB
section .text
global _start
_start:
    mov eax, 15
    imul eax, 3
    sub eax, 3
    mov edi, eax
    mov eax, 60
    syscall
