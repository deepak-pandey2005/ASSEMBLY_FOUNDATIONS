; Kata Solution (39_lockfree_spsc_ring_buffer): Practice kata for 39_lockfree_spsc_ring_buffer: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
