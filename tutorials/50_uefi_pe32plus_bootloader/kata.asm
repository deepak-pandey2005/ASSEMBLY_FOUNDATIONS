; Kata (50_uefi_pe32plus_bootloader): Practice kata for 50_uefi_pe32plus_bootloader: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
