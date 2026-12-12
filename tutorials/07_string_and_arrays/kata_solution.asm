; Kata Solution (07_string_and_arrays): Compute strlen('Assembly') = 8 using scasb or loop
section .data
s: db 'Assembly', 0
section .text
global _start
_start:
    lea rdi, [rel s]
    xor eax, eax
.l: cmp byte [rdi + rax], 0
    je .d
    inc eax
    jmp .l
.d: mov edi, eax
    mov eax, 60
    syscall
