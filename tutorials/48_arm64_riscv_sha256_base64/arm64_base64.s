// ==============================================================================
// tutorials/48_arm64_riscv_sha256_base64/arm64_base64.s
// Runnable AArch64 Base64 Encoder ("ASM" -> "QVNN") verified via qemu-aarch64
// ==============================================================================
//
// AArch64 BIT-FIELD PACKING & BASE64 LOOKUP PIPELINE:
// +----------------------------------------------------------------------------+
// | Input "ASM" = [0x41 ('A'), 0x53 ('S'), 0x4D ('M')]                         |
// |   ldrb w1/w2/w3 (zero-extends byte -> 32-bit W-reg, zeros X-reg[63:32])    |
// |   Pack 24-bit triple in W4 = (0x41<<16) | (0x53<<8) | 0x4D = 0x41534D      |
// |                                                                            |
// | Extract 4x 6-bit indices (mask 0x3F):                                      |
// |   [23:18] (w4>>18)&0x3F = 16 -> b64[16] = 'Q' -> out[0]                    |
// |   [17:12] (w4>>12)&0x3F = 21 -> b64[21] = 'V' -> out[1]                    |
// |   [11: 6] (w4>> 6)&0x3F = 13 -> b64[13] = 'N' -> out[2]                    |
// |   [ 5: 0] (w4    )&0x3F = 13 -> b64[13] = 'N' -> out[3]                    |
// |                                                                            |
// | Indexed load `ldrb w9, [x6, x8]` computes effective addr X6 + X8 in 1 op!  |
// | sys_write(X8=64, X0=1, X1=&msg, X2=31) -> svc #0 -> prints "... -> QVNN"   |
// +----------------------------------------------------------------------------+
// ==============================================================================
.section .data
b64: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
inp: .ascii "ASM"
msg: .ascii "[+] [ARM64 Base64] ASM -> "
out: .ascii "????\n"

.section .text
.global _start
_start:
    adrp x0, inp                    // X0 = 4KB page base of inp
    add  x0, x0, :lo12:inp          // X0 = exact 64-bit address of "ASM"
    ldrb w1, [x0, #0]               // B0 = 'A' (0x41), zero-extended to 32-bit W1
    ldrb w2, [x0, #1]               // B1 = 'S' (0x53), zero-extended to 32-bit W2
    ldrb w3, [x0, #2]               // B2 = 'M' (0x4D), zero-extended to 32-bit W3

    // Pack 24-bit triple in w4: (B0 << 16) | (B1 << 8) | B2
    lsl w4, w1, #16                 // W4 = B0 << 16
    lsl w5, w2, #8                  // W5 = B1 << 8
    orr w4, w4, w5                  // W4 = (B0 << 16) | (B1 << 8)
    orr w4, w4, w3                  // W4 = 24-bit packed triple 0x41534D

    adrp x6, b64                    // X6 = page base of 64-byte Base64 alphabet
    add  x6, x6, :lo12:b64          // X6 = &b64[0]
    adrp x7, out                    // X7 = page base of output buffer
    add  x7, x7, :lo12:out          // X7 = &out[0]

    lsr w8, w4, #18                 // W8 = bits [23:18]
    and w8, w8, #0x3F               // Mask to 6-bit index (0..63); zero-extends X8[63:32]
    ldrb w9, [x6, x8]               // Load b64[X8] via base+index addressing
    strb w9, [x7, #0]               // Store Base64 char 0 ('Q') into out[0]

    lsr w8, w4, #12                 // W8 = bits [17:12]
    and w8, w8, #0x3F               // Mask to 6-bit index
    ldrb w9, [x6, x8]               // Load b64[X8]
    strb w9, [x7, #1]               // Store Base64 char 1 ('V') into out[1]

    lsr w8, w4, #6                  // W8 = bits [11:6]
    and w8, w8, #0x3F               // Mask to 6-bit index
    ldrb w9, [x6, x8]               // Load b64[X8]
    strb w9, [x7, #2]               // Store Base64 char 2 ('N') into out[2]

    and w8, w4, #0x3F               // W8 = bits [5:0]
    ldrb w9, [x6, x8]               // Load b64[X8]
    strb w9, [x7, #3]               // Store Base64 char 3 ('N') into out[3]

    // sys_write(1, msg, 31) -> prints msg + contiguous out ("QVNN\n")
    mov x8, #64                     // X8 = 64 (__NR_write on AArch64)
    mov x0, #1                      // X0 = 1 (STDOUT_FILENO)
    adrp x1, msg                    // X1 = page base of msg
    add  x1, x1, :lo12:msg          // X1 = &msg
    mov x2, #31                     // X2 = 26 (msg) + 5 (out) = 31 bytes
    svc #0                          // EL0 -> EL1 kernel syscall

    mov x8, #93                     // X8 = 93 (__NR_exit on AArch64)
    mov x0, #0                      // X0 = 0 (EXIT_SUCCESS)
    svc #0
