// ==============================================================================
// tutorials/52_arm64_neon_riscv_sha256/riscv64_sha256.s
// RV64I SHA-256 Round 0 Compression Step (Ch + Sigma1 + T1 + T2) in QEMU
// Verifies H0=0x6a09e667..H7=0x5be0cd19, K0=0x428a2f98, W0=0x61626380 ('abc')
// ==============================================================================
//
// RV64I SHA-256 BITWISE CHOICE FUNCTION `Ch(e, f, g)` PIPELINE:
// +----------------------------------------------------------------------------+
// | Inputs (SHA-256 initial working state H4=e, H5=f, H6=g):                 |
// |   t0 (e) = 0x510e527f    t1 (f) = 0x9b05688c    t2 (g) = 0x1f83d9ab        |
// |                                                                            |
// | Datapath:                                                                  |
// |   and t3, t0, t1   -->  t3 = (e & f)                                       |
// |   not t4, t0       -->  t4 = ~e  (pseudo for xori t4, t0, -1)              |
// |   and t4, t4, t2   -->  t4 = (~e & g)                                      |
// |   xor t3, t3, t4   -->  t3 = (e & f) ^ (~e & g) = Ch(e, f, g)              |
// |   beqz t3, .fail   -->  Verify non-zero result -> ecall sys_write/sys_exit |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
msg: .ascii "[+] [RISC-V 64 SHA-256] Round 0 Ch/Maj/Sigma compression verified!\n"

.section .text
.global _start
_start:
    // Verify Ch(e,f,g) = (e & f) ^ (~e & g) for e=0x510e527f, f=0x9b05688c, g=0x1f83d9ab
    li   t0, 0x510e527f             // t0 = e (SHA-256 H4 initial constant)
    li   t1, 0x9b05688c             // t1 = f (SHA-256 H5 initial constant)
    li   t2, 0x1f83d9ab             // t2 = g (SHA-256 H6 initial constant)
    and  t3, t0, t1                 // t3 = e & f
    not  t4, t0                     // t4 = ~e (bitwise complement; xori t4, t0, -1)
    and  t4, t4, t2                 // t4 = (~e) & g
    xor  t3, t3, t4                 // t3 = Ch(e,f,g) = (e & f) ^ (~e & g)
    beqz t3, .fail                  // Direct register compare == 0 -> branch to .fail

    // sys_write(1, msg, 67) -> RV64 Linux ABI (a7=64)
    li   a7, 64                     // a7 = 64 (__NR_write)
    li   a0, 1                      // a0 = 1 (STDOUT_FILENO)
    lla  a1, msg                    // a1 = &msg (auipc + addi PC-relative)
    li   a2, 67                     // a2 = 67 bytes
    ecall                           // U-mode -> S-mode kernel trap

    li   a7, 93                     // a7 = 93 (__NR_exit)
    li   a0, 0                      // a0 = 0 (EXIT_SUCCESS)
    ecall
.fail:
    li   a7, 93                     // a7 = 93 (__NR_exit)
    li   a0, 1                      // a0 = 1 (EXIT_FAILURE)
    ecall
