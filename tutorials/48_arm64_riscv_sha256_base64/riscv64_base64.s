// ==============================================================================
// tutorials/48_arm64_riscv_sha256_base64/riscv64_base64.s
// Runnable RV64I Base64 Encoder ("ASM" -> "QVNN") verified via qemu-riscv64
// ==============================================================================
.section .data
b64: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
inp: .ascii "ASM"
msg: .ascii "[+] [RISC-V Base64] ASM -> "
out: .ascii "????\n"

.section .text
.global _start
_start:
    lla  t0, inp
    lbu  t1, 0(t0)
    lbu  t2, 1(t0)
    lbu  t3, 2(t0)

    slli t1, t1, 16
    slli t2, t2, 8
    or   t1, t1, t2
    or   t1, t1, t3                     // 24-bit triple

    lla  t4, b64
    lla  t5, out

    srli t6, t1, 18
    andi t6, t6, 0x3F
    add  t6, t4, t6
    lbu  t6, 0(t6)
    sb   t6, 0(t5)

    srli t6, t1, 12
    andi t6, t6, 0x3F
    add  t6, t4, t6
    lbu  t6, 0(t6)
    sb   t6, 1(t5)

    srli t6, t1, 6
    andi t6, t6, 0x3F
    add  t6, t4, t6
    lbu  t6, 0(t6)
    sb   t6, 2(t5)

    andi t6, t1, 0x3F
    add  t6, t4, t6
    lbu  t6, 0(t6)
    sb   t6, 3(t5)

    // sys_write(1, msg, 32)
    li   a7, 64
    li   a0, 1
    lla  a1, msg
    li   a2, 32
    ecall

    li   a7, 93
    li   a0, 0
    ecall
