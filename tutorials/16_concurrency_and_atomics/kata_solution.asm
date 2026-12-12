; Kata Solution (16_concurrency_and_atomics): Atomic increment counter from 41 to 42 with LOCK XADD
section .data
cnt: dd 41
section .text
global _start
_start:
    mov eax, 1
    lock xadd [rel cnt], eax
    mov edi, [rel cnt]
    mov eax, 60
    syscall
