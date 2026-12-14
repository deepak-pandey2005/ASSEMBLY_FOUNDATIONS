# Assembly Foundations — System Architecture & Diagrams

## 1. Curriculum & Project Progression (Parts I–VI)
```mermaid
flowchart LR
    P1["Part I: 01-08\nCore x86-64 + GAS"] --> P2["Part II: 09-14\nOS, Sockets & MBR"]
    P2 --> P3["Part III: 15-22\nAVX2, Atomics & ELF"]
    P3 --> P4["Part IV: 23-30\nTelemetry, epoll & Seccomp"]
    P4 --> P5["Part V: 31-41\nclone, Futex, io_uring & ptrace"]
    P5 --> P6["Part VI: 42-52\nAES-NI, Kernel64, UEFI & ARM64"]
    P6 --> PR["26 Standalone Projects\n(JIT, Linker, B-Tree, Proxy)"]
```

## 2. Shared Runtime (`lib/`) Dependency Graph
```mermaid
flowchart TD
    IO["lib/io.inc\nSyscalls, WRITE_FD, RDTSC"]
    SIMD["lib/simd.inc\nAVX2_MEMZERO_32, AVX2_STRLEN"]
    CRYPTO["lib/crypto.inc\nCRC32C_8B, CHACHA_QR"]
    NET["lib/net.inc\nepoll, SO_REUSEPORT, SOCKADDR_IN_ANY"]
    ELF["lib/elf.inc\nElf64_Ehdr, Phdr, DT_*, R_X86_64_*"]

    IO --> PROJ["26 Standalone Projects"]
    IO --> TUT["52 Tutorial Modules"]
    SIMD --> PROJ
    CRYPTO --> PROJ
    NET --> PROJ
    ELF --> PROJ
```

## 3. Bare-Metal 64-Bit Long-Mode Boot Flow (`44` & `49`)
```mermaid
flowchart TD
    MBR["Stage 1 MBR (0x7C00, 512B)\nBIOS int 0x13 -> 0x7E00"] --> PT["Setup 4-Level Paging\nPML4 -> PDPT -> PD (2MiB)"]
    PT --> EFER["CR4.PAE=1, IA32_EFER.LME=1\nCR0.PE|PG=1, GDT64"]
    EFER --> K64["64-Bit Long Mode (CS=0x08)\nCOM1 UART + PIT + 256-IDT + Scheduler"]
```
