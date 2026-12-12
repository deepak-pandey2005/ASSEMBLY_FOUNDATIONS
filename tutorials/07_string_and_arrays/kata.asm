; Kata (07_string_and_arrays): Compute strlen('Assembly') = 8 using scasb or loop
section .data
s: db 'Assembly', 0
section .text
global _start
_start:
    lea rdi, [rel s]
    ; TODO: compute length in eax
    mov edi, eax
    mov eax, 60
    syscall
