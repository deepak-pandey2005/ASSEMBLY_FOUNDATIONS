; Kata (38_linux_io_uring_async_io): Practice kata for 38_linux_io_uring_async_io: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
