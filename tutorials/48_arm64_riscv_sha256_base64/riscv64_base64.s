// ==============================================================================
// tutorials/48_arm64_riscv_sha256_base64/riscv64_base64.s
// Runnable RV64I Base64 Encoder ("ASM" -> "QVNN") verified via qemu-riscv64
// ==============================================================================
//
// RV64I BIT-FIELD PACKING & BASE64 LOOKUP PIPELINE:
// +----------------------------------------------------------------------------+
// | Input "ASM" = [0x41 ('A'), 0x53 ('S'), 0x4D ('M')]                         |
// |   lbu t1/t2/t3: zero-extending unsigned byte loads into 64-bit GPRs        |
// |   Pack 24-bit triple in t1 = (t1<<16) | (t2<<8) | t3 = 0x41534D            |
// |                                                                            |
// | Extract 4x 6-bit indices (RV64I has base+imm12 only, so add t6, t4, t6):   |
// |   (t1>>18)&0x3F = 16 -> *(t4+16) = 'Q' -> out[0]                           |
// |   (t1>>12)&0x3F = 21 -> *(t4+21) = 'V' -> out[1]                           |
// |   (t1>> 6)&0x3F = 13 -> *(t4+13) = 'N' -> out[2]                           |
// |   (t1    )&0x3F = 13 -> *(t4+13) = 'N' -> out[3]                           |
// |                                                                            |
// | sys_write(a7=64, a0=1, a1=&msg, a2=32) -> ecall -> prints "... -> QVNN"    |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
b64: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
inp: .ascii "ASM"
msg: .ascii "[+] [RISC-V Base64] ASM -> "
out: .ascii "????\n"

.section .text
.global _start
_start:
    lla  t0, inp                    // t0 = PC-relative address of "ASM" (auipc+addi)
    lbu  t1, 0(t0)                  // t1 = 'A' (0x41), unsigned byte load
    lbu  t2, 1(t0)                  // t2 = 'S' (0x53)
    lbu  t3, 2(t0)                  // t3 = 'M' (0x4D)

    slli t1, t1, 16                 // t1 = B0 << 16
    slli t2, t2, 8                  // t2 = B1 << 8
    or   t1, t1, t2                 // t1 = (B0 << 16) | (B1 << 8)
    or   t1, t1, t3                 // t1 = 24-bit packed triple 0x41534D

    lla  t4, b64                    // t4 = &b64[0] (Base64 alphabet table)
    lla  t5, out                    // t5 = &out[0] (4-byte output + '\n')

    srli t6, t1, 18                 // t6 = bits [23:18]
    andi t6, t6, 0x3F               // Mask 6-bit index (0..63)
    add  t6, t4, t6                 // Compute pointer &b64[idx] (RV64I lacks reg+reg load)
    lbu  t6, 0(t6)                  // Load Base64 char 0 ('Q')
    sb   t6, 0(t5)                  // Store into out[0]

    srli t6, t1, 12                 // t6 = bits [17:12]
    andi t6, t6, 0x3F               // Mask 6-bit index
    add  t6, t4, t6                 // &b64[idx]
    lbu  t6, 0(t6)                  // Load Base64 char 1 ('V')
    sb   t6, 1(t5)                  // Store into out[1]

    srli t6, t1, 6                  // t6 = bits [11:6]
    andi t6, t6, 0x3F               // Mask 6-bit index
    add  t6, t4, t6                 // &b64[idx]
    lbu  t6, 0(t6)                  // Load Base64 char 2 ('N')
    sb   t6, 2(t5)                  // Store into out[2]

    andi t6, t1, 0x3F               // t6 = bits [5:0]
    add  t6, t4, t6                 // &b64[idx]
    lbu  t6, 0(t6)                  // Load Base64 char 3 ('N')
    sb   t6, 3(t5)                  // Store into out[3]

    // sys_write(1, msg, 32) -> prints msg + contiguous out ("QVNN\n")
    li   a7, 64                     // a7 = 64 (__NR_write on RISC-V)
    li   a0, 1                      // a0 = 1 (STDOUT_FILENO)
    lla  a1, msg                    // a1 = &msg
    li   a2, 32                     // a2 = 27 (msg) + 5 (out) = 32 bytes
    ecall                           // U-mode -> S-mode kernel trap

    li   a7, 93                     // a7 = 93 (__NR_exit on RISC-V)
    li   a0, 0                      // a0 = 0 (EXIT_SUCCESS)
    ecall
