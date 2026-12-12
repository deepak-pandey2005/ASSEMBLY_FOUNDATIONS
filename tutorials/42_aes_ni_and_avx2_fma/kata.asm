; Kata (42_aes_ni_and_avx2_fma): Practice kata for 42_aes_ni_and_avx2_fma: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
