; Kata (44_baremetal_long_mode_paging): Practice kata for 44_baremetal_long_mode_paging: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
