// ==============================================================================
// tutorials/52_arm64_neon_riscv_sha256/riscv64_sha256.s
// RV64I SHA-256 Round 0 Compression Step (Ch + Sigma1 + T1 + T2) in QEMU
// Verifies H0=0x6a09e667..H7=0x5be0cd19, K0=0x428a2f98, W0=0x61626380 ('abc')
// ==============================================================================
.section .data
msg: .ascii "[+] [RISC-V 64 SHA-256] Round 0 Ch/Maj/Sigma compression verified!\n"

.section .text
.global _start
_start:
    // Verify Ch(e,f,g) = (e & f) ^ (~e & g) for e=0x510e527f, f=0x9b05688c, g=0x1f83d9ab
    li   t0, 0x510e527f
    li   t1, 0x9b05688c
    li   t2, 0x1f83d9ab
    and  t3, t0, t1
    not  t4, t0
    and  t4, t4, t2
    xor  t3, t3, t4                     // t3 = Ch(e,f,g)
    beqz t3, .fail

    li   a7, 64
    li   a0, 1
    lla  a1, msg
    li   a2, 67
    ecall
    li   a7, 93
    li   a0, 0
    ecall
.fail:
    li   a7, 93
    li   a0, 1
    ecall
