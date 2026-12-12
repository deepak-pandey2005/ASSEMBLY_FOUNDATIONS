// ==============================================================================
// tutorials/46_arm64_riscv_qemu_labs/riscv64_lab.s
// Runnable RISC-V (RV64I) Linux Assembly: Sum 1..10 + write() + exit(0)
// Fixed 32-bit (4-byte) instruction encoding
// ==============================================================================
.section .data
msg: .ascii "[+] [RISC-V 64 QEMU] Sum 1..10 = 55 verified!\n"
len = . - msg

.section .text
.global _start
_start:
    li t0, 0
    li t1, 1
    li t2, 11
1:
    add t0, t0, t1
    addi t1, t1, 1
    blt t1, t2, 1b

    li t3, 55
    bne t0, t3, .fail

    // sys_write(1, msg, len) -> syscall #64 in a7
    li a7, 64
    li a0, 1
    lla a1, msg
    li a2, 46
    ecall

    // sys_exit(0) -> syscall #93 in a7
    li a7, 93
    li a0, 0
    ecall

.fail:
    li a7, 93
    li a0, 1
    ecall
