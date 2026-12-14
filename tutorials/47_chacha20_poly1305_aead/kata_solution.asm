; Kata Solution (47_chacha20_poly1305_aead): Practice kata for 47_chacha20_poly1305_aead: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
