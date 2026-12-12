; Kata (04_control_flow): Sum 1..9 (= 45) - 3 = 42 in a loop
section .text
global _start
_start:
    xor eax, eax
    mov ecx, 9
.l:
    ; TODO: add ecx to eax and loop
    sub eax, 3
    mov edi, eax
    mov eax, 60
    syscall
