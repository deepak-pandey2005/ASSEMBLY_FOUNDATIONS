; Kata Solution (02_registers_and_memory): Zero-extend 32-bit write to 64-bit RAX (0x12345678)
section .text
global _start
_start:
    mov rax, 0xFFFFFFFF00000000
    mov eax, 42
    mov edi, eax
    mov eax, 60
    syscall
