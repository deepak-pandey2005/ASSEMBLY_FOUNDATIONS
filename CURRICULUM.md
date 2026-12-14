# Assembly Foundations — Structured Curriculum Navigator (Parts I–VI)

Use this navigator alongside [`readme.md`](readme.md) and [`ROADMAP.md`](ROADMAP.md) to browse modules by track, syntax, and tooling.

## Shared Runtime (`lib/`)
- [`lib/io.inc`](lib/io.inc) — Linux x86-64 syscall numbers, `EXIT_CODE`, `WRITE_FD`, `RDTSC_START`/`RDTSC_END`
- [`lib/simd.inc`](lib/simd.inc) — AVX2 `AVX2_MEMZERO_32`, `AVX2_STRLEN`
- [`lib/crypto.inc`](lib/crypto.inc) — `CRC32C_8B`, `CHACHA_QR`
- [`lib/net.inc`](lib/net.inc) — Socket, `epoll`, `SO_REUSEPORT`, `SOCKADDR_IN_ANY`
- [`lib/elf.inc`](lib/elf.inc) — ELF64 `Ehdr`, `Phdr`, `DT_*`, `R_X86_64_*` constants

## Interactive Tooling (`scripts/`)
- [`scripts/tui_launcher.py`](scripts/tui_launcher.py) — Interactive Terminal TUI Explorer
- [`scripts/web_dashboard.py`](scripts/web_dashboard.py) — Local HTTP Web Dashboard (`http://127.0.0.1:8765`)
- [`scripts/asm_visualizer.py`](scripts/asm_visualizer.py) — Register/RFLAGS/Disassembly & HTML Visualizer
- [`scripts/trace_regs.sh`](scripts/trace_regs.sh) — GDB-batch register & stack tracer
- [`scripts/rdtsc_bench.sh`](scripts/rdtsc_bench.sh) — Microbenchmark runner
- [`scripts/size_report.sh`](scripts/size_report.sh) — ELF section size reporter

## Curriculum Parts
- **Part I (01–08):** Core x86-64 Fundamentals, Registers, Arithmetic, Control Flow, ABI, Syscalls, Strings, GDB (+ NASM & GAS dual syntax)
- **Part II (09–14):** `mmap`, `fork`/IPC, TCP Sockets, Framebuffer Graphics, Base64, Bare-Metal Bootloader
- **Part III (15–22):** AVX2 SIMD, Atomics, C/Python FFI, Hashing, ELF Internals, Cross-Arch, Audio, Binary Security
- **Part IV (23–30):** CPU Telemetry, Signals, x87 FPU, ANSI Raw I/O, ELF Golfing, Timers, `epoll`, Seccomp
- **Part V (31–41):** `sys_clone`, Virtualization Detection, `sys_brk`, Port I/O, Futex, Inotify, `perf_event`, `io_uring`, SPSC Ring, `memfd`, `ptrace`
- **Part VI (42–48+):** AES-NI + FMA, AVX-512 + CPUID, 64-Bit Long Mode Kernel, eBPF VM, ARM64/RISC-V QEMU Labs, ChaCha20, ARM64/RISC-V Base64/SHA-256
