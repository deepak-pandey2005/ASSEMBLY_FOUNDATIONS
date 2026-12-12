; Kata Solution (19_elf_internals_and_linking): Practice kata for 19_elf_internals_and_linking: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
