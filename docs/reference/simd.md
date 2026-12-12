# x86-64 SIMD, Hardware Crypto & ISA Extension Reference

## 1. Register Hierarchy (`XMM` / `YMM` / `ZMM`)
```text
ZMM0 (512-bit, 64 B) : [                 Upper 256 bits                 |     YMM0 (256-bit)     ]
YMM0 (256-bit, 32 B) :                                                  [ Upper 128b | XMM0 (128b) ]
```
- **Rule:** Always execute `vzeroupper` after `YMM`/`ZMM` code before calling scalar/SSE functions to avoid AVX→SSE transition stalls.

---

## 2. Core Instruction Quick Reference

| ISA | Instructions | Primary Use in This Repo |
|---|---|---|
| **AVX2** | `vmovdqa`/`vmovdqu`, `vpaddd`, `vpmulld`, `vpshufb`, `vpcmpeqb`, `vpmovmskb`, `vpsadbw`, `vpbroadcastd` | Raytracer (`04`), Base64 (`05`), JSON (`08`), `tar` (`11`), WebSocket (`15`), `strlen_opt` (`07`) |
| **FMA3** | `vfmadd231ps`, `vfmadd231pd` | Single-cycle `dst = a * b + c` (`42_aes_ni_and_avx2_fma`) |
| **BMI1/2** | `tzcnt`, `blsr`, `rorx` | Bitmask scanning (`08_json_parser`), non-destructive rotate (`06_sha256_hasher`) |
| **SSE4.2** | `crc32` | Hardware Castagnoli CRC32C (`14_lsm_wal_storage_engine`) |
| **AES-NI** | `aeskeygenassist`, `aesenc`, `aesenclast` | Hardware AES-128 (`42_aes_ni_and_avx2_fma`) |
| **SHA-NI** | `sha256rnds2`, `sha256msg1`, `sha256msg2` | Hardware SHA-256 (`06_sha256_hasher/sha256_shani.asm`) |
| **AVX-512** | `kmovw`, `vmovdqa32`, `vpaddd zmm {k1}{z}` | 512-bit masked ops (`43_avx512_masking_and_zmm`) |

---

## 3. Runtime `CPUID` Feature Detection (`EAX=7, ECX=0`)
```text
EBX Bit  5 -> AVX2          EBX Bit 16 -> AVX-512F       EBX Bit 29 -> SHA-NI
EBX Bit  3 -> BMI1          EBX Bit  8 -> BMI2
CPUID EAX=1: ECX Bit 12 -> FMA | ECX Bit 20 -> SSE4.2 | ECX Bit 25 -> AES-NI
```
