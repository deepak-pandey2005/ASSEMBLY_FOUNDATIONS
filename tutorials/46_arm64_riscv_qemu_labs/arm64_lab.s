// ==============================================================================
// tutorials/46_arm64_riscv_qemu_labs/arm64_lab.s
// Runnable ARM64 (AArch64) Linux Assembly: Sum 1..10 + write() + exit(0)
// Fixed 32-bit (4-byte) little-endian instruction encoding
// ==============================================================================
.section .data
msg: .ascii "[+] [ARM64 QEMU] Sum 1..10 = 55 verified!\n"
len = . - msg

.section .text
.global _start
_start:
    // Sum 1..10 in x1
    mov x1, #0
    mov x2, #1
1:
    add x1, x1, x2
    add x2, x2, #1
    cmp x2, #11
    b.lt 1b

    // Verify x1 == 55
    cmp x1, #55
    b.ne .fail

    // sys_write(1, msg, len) -> syscall #64 in x8
    mov x8, #64
    mov x0, #1
    adrp x1, msg
    add x1, x1, :lo12:msg
    mov x2, #len
    svc #0

    // sys_exit(0) -> syscall #93 in x8
    mov x8, #93
    mov x0, #0
    svc #0

.fail:
    mov x8, #93
    mov x0, #1
    svc #0
