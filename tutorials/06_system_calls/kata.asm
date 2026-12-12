; Kata (06_system_calls): Write 3 bytes 'OK\n' to stdout (fd=1) via sys_write (1)
section .data
msg: db 'OK', 10
section .text
global _start
_start:
    ; TODO: sys_write(1, msg, 3)
    mov eax, 60
    xor edi, edi
    syscall
