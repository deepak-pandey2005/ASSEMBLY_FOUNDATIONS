; Kata (02_registers_and_memory): Zero-extend 32-bit write to 64-bit RAX (0x12345678)
section .text
global _start
_start:
    mov rax, 0xFFFFFFFF00000000
    ; TODO: write 0x2A into eax (clears upper 32 bits!)
    mov rdi, rax
    mov eax, 60
    syscall
