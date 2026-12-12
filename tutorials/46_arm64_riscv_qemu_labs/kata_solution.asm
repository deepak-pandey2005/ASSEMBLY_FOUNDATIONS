; Kata Solution (46_arm64_riscv_qemu_labs): Practice kata for 46_arm64_riscv_qemu_labs: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        mov eax, 60
    mov edi, 42
    syscall
