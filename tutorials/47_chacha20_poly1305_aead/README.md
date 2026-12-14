# Module 47: ChaCha20 Stream Cipher (Scalar vs. SIMD Row-Parallel)

Implements the 20-round **ChaCha20** block function verified against **RFC 8439 Section 2.3.2** (`0xE4E7F110`).

## Byte-by-Byte 4×4 32-Bit State Matrix (`XMM0..XMM3`)
```text
XMM0: [ "expa" | "nd 3" | "2-by" | "te k" ]   (Constants)
XMM1: [  Key0  |  Key1  |  Key2  |  Key3  ]   (256-bit Key low)
XMM2: [  Key4  |  Key5  |  Key6  |  Key7  ]   (256-bit Key high)
XMM3: [ Counter| Nonce0 | Nonce1 | Nonce2 ]   (32b Ctr + 96b Nonce)
```
