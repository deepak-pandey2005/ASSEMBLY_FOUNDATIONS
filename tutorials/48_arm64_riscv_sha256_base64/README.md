# Module 48: Cross-Architecture ARM64 & RISC-V Base64 Encoder

Implements RFC 4648 24-bit → 4×6-bit Base64 packing in **AArch64** (`arm64_base64.s`) and **RISC-V 64** (`riscv64_base64.s`), assembled with `clang` + `ld.lld` and verified under `qemu-aarch64` / `qemu-riscv64`.

## Byte-by-Byte 24-Bit → 4×6-Bit Packing
```text
Input:  'A' (0x41) | 'S' (0x53) | 'M' (0x4D)  -> 0x41534D
6-bit:  010000 (16='Q') | 010101 (21='V') | 001101 (13='N') | 001101 (13='N')
Output: "QVNN"
```
