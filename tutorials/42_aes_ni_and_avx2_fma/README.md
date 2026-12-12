# Module 42: Hardware AES-NI & AVX2 FMA

Demonstrates hardware-accelerated **AES-128** encryption (`aeskeygenassist`, `aesenc`, `aesenclast`) verified against the **NIST FIPS-197 Appendix B** test vector, alongside **AVX2 FMA** (`vfmadd231ps`).

## Byte-by-Byte AES-128 State Matrix (`XMM0`)
```text
Byte:   0    1    2    3    4    5    6    7    8    9   10   11   12   13   14   15
     +----+----+----+----+----+----+----+----+----+----+----+----+----+----+----+----+
XMM0 |s0,0|s1,0|s2,0|s3,0|s0,1|s1,1|s2,1|s3,1|s0,2|s1,2|s2,2|s3,2|s0,3|s1,3|s2,3|s3,3|
     +----+----+----+----+----+----+----+----+----+----+----+----+----+----+----+----+
```
