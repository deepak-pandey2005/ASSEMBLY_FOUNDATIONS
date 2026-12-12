; Kata (19_elf_internals_and_linking): Practice kata for 19_elf_internals_and_linking: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
