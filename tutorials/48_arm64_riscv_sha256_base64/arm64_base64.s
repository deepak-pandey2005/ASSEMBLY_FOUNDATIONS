// ==============================================================================
// tutorials/48_arm64_riscv_sha256_base64/arm64_base64.s
// Runnable AArch64 Base64 Encoder ("ASM" -> "QVNN") verified via qemu-aarch64
// ==============================================================================
.section .data
b64: .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
inp: .ascii "ASM"
msg: .ascii "[+] [ARM64 Base64] ASM -> "
out: .ascii "????\n"

.section .text
.global _start
_start:
    adrp x0, inp
    add  x0, x0, :lo12:inp
    ldrb w1, [x0, #0]                   // B0
    ldrb w2, [x0, #1]                   // B1
    ldrb w3, [x0, #2]                   // B2

    // Pack 24-bit triple in w4: (B0 << 16) | (B1 << 8) | B2
    lsl w4, w1, #16
    lsl w5, w2, #8
    orr w4, w4, w5
    orr w4, w4, w3

    adrp x6, b64
    add  x6, x6, :lo12:b64
    adrp x7, out
    add  x7, x7, :lo12:out

    lsr w8, w4, #18
    and w8, w8, #0x3F
    ldrb w9, [x6, x8]
    strb w9, [x7, #0]

    lsr w8, w4, #12
    and w8, w8, #0x3F
    ldrb w9, [x6, x8]
    strb w9, [x7, #1]

    lsr w8, w4, #6
    and w8, w8, #0x3F
    ldrb w9, [x6, x8]
    strb w9, [x7, #2]

    and w8, w4, #0x3F
    ldrb w9, [x6, x8]
    strb w9, [x7, #3]

    // sys_write(1, msg, 31)
    mov x8, #64
    mov x0, #1
    adrp x1, msg
    add  x1, x1, :lo12:msg
    mov x2, #31
    svc #0

    mov x8, #93
    mov x0, #0
    svc #0
