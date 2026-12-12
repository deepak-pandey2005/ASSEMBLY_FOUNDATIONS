; Kata Solution (11_socket_networking): Practice kata for 11_socket_networking: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
