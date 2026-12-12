# Module 43: AVX-512 512-Bit `ZMM` Registers & `k1..k7` Opmask Predicates

Demonstrates EVEX-encoded 512-bit vector instructions (`vpaddd zmm0 {k1}{z}, zmm1, zmm2`, `vpcmpeqd k2`) verified under `qemu-x86_64 -cpu max`.

## Byte-by-Byte `ZMM` (64-Byte) & Opmask `k1` Layout
```text
ZMM0 (512 bits = 64 bytes = 16 x 32-bit lanes):
  [ L0..L3 (128b) | L4..L7 (128b) | L8..L11 (128b) | L12..L15 (128b) ]
k1 = 0x5555 (0101_0101_0101_0101b):
  L0,L2,...,L14 = a[i] + b[i];  L1,L3,...,L15 = 0 (zero-masking {z})
```
