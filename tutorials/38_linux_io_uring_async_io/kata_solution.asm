; Kata Solution (38_linux_io_uring_async_io): Practice kata for 38_linux_io_uring_async_io: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
