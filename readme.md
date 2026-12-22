# Assembly Foundations 🏛️⚡

> A comprehensive, hands-on, step-by-step tutorial curriculum, low-level systems reference library, and full-scale real-world project suite covering x86 and x86-64 assembly, Linux OS internals, raw TCP networking, pixel graphics, data encoding, bare-metal OS bootloaders, AVX2 SIMD vectorization, hardware atomics, C/Python FFI interop, cryptography, ELF internals, audio synthesis, binary security, CPU telemetry, signal handling, x87 FPU math, ANSI terminal control, ELF golfing, kernel high-resolution timers, high-concurrency event-driven `epoll` architecture, and Linux Seccomp syscall sandboxing.

---

## 🚀 Quick Start

Build and test all 41 guided modules and 12 standalone projects with a single command:

```bash
# Clone and enter the workspace
cd ASSEMBLY_FOUNDATIONS

# Build all 41 tutorial programs and 12 standalone projects
make all

# Run the automated verification test suite across everything
make test

# Test the high-concurrency epoll async server
make test-epoll

# Test the pure assembly HTTP web server daemon
make test-network
```

Inspect any binary in GDB with Intel disassembly layout:
```bash
make debug
```

---

## 🏗️ Standalone Assembly Projects

These are complete, full-scale applications written entirely in x86-64 assembly with **zero external C runtime** dependencies. Each project has its own dedicated directory, documentation, and independent `Makefile`:

| Project | Name & Directory | Key Features | Standalone Build |
|---|---|---|---|
| **01** | [**Interactive Terminal Snake Game**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/01_interactive_snake_game/README.md) | Non-canonical unbuffered raw terminal I/O via `sys_ioctl`, ANSI color engine, circular snake segment tracking, real-time keyboard handling (`W`/`A`/`S`/`D`), food collision, wall collisions | `cd projects/01_interactive_snake_game && make && ./snake` |
| **02** | [**HTTP/1.1 Server Daemon**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/02_http_server_daemon/README.md) | Multi-route web server (`/`, `/api/status`, 404), `SO_REUSEADDR` socket options, HTTP request header parsing, JSON and HTML response streaming | `cd projects/02_http_server_daemon && make test` |
| **03** | [**Polyphonic WAV Synthesizer**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/03_wav_audio_generator/README.md) | 44-byte dynamic RIFF/WAVE header generator, 44.1kHz 16-bit stereo PCM audio engine, dual-tone harmonic chord synthesis with ADSR exponential amplitude decay envelope | `cd projects/03_wav_audio_generator && make run` |
| **04** | [**3D Sphere Raytracer**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/04_raytracer_ppm/README.md) | Mathematical primary ray generation, vector dot products, quadratic ray-sphere intersection solver, Lambertian diffuse surface lighting with directional light source, Netpbm PPM renderer | `cd projects/04_raytracer_ppm && make run` |
| **05** | [**Streaming Base64 CLI Converter**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/05_base64_file_converter/README.md) | Streaming 4KB block disk buffer I/O, 24-bit to 4x6-bit Base64 bit alignment, automated MIME 76-column line-wrapping, tail padding (`=`/`==`) | `cd projects/05_base64_file_converter && make test` |
| **06** | [**SHA-256 Cryptographic Hasher CLI**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/06_sha256_hasher/README.md) | FIPS 180-4 standard, 64-round constants, message schedule expansion ($W_0 \dots W_{63}$), compression loop, NIST test vector verified | `cd projects/06_sha256_hasher && make test` |
| **07** | [**Memory-Mapped Persistent KV Store**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/07_mmap_key_value_store/README.md) | Disk-persistent binary table engine via `sys_open`, `sys_ftruncate`, `sys_mmap` (`MAP_SHARED`), and `sys_msync`; `set`, `get`, and `dump` | `cd projects/07_mmap_key_value_store && make test` |
| **08** | [**Streaming JSON Lexer & Parser**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/08_json_parser/README.md) | RFC 8259-compliant zero-copy tokenization, string/integer/boolean literal parsing, object key search & AST field extraction | `cd projects/08_json_parser && make test` |
| **09** | [**CHIP-8 Virtual Machine & CPU**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/09_chip8_emulator/README.md) | 4KB virtual RAM, 16 8-bit registers, 16-bit index & PC, 64x32 monochrome display, full opcode decoding & sprite renderer | `cd projects/09_chip8_emulator && make test` |
| **10** | [**RFC 1035 DNS Resolver CLI**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/10_dns_client/README.md) | Raw UDP sockets (`SOCK_DGRAM`), binary DNS header & QNAME encoding, compression pointer parsing, IPv4 resolution | `cd projects/10_dns_client && make test` |
| **11** | [**POSIX tar Archiver & Extractor**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/11_tar_archiver/README.md) | POSIX ustar 512-byte block format, octal serialization, header checksums, GNU tar interoperability | `cd projects/11_tar_archiver && make test` |
| **12** | [**Brainfuck JIT Compiler**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/12_brainfuck_jit/README.md) | Dynamic x86-64 machine code generation (`sys_mmap` RWX), run-length coalescing, zero-cell peephole optimization, RDTSC telemetry | `cd projects/12_brainfuck_jit && make test` |
| **13** | [**Regex/Pattern Native JIT Compiler**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/13_regex_jit_compiler/README.md) | Compiles pattern literals & wildcards into RWX `mmap` x86-64 machine code with `rel8` backpatching | `cd projects/13_regex_jit_compiler && make test` |
| **14** | [**Persistent CRC32C WAL Storage Engine**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/14_lsm_wal_storage_engine/README.md) | Append-only `fsync`-durable WAL with hardware SSE4.2 `crc32` integrity & AVX2 reverse-scan lookup | `cd projects/14_lsm_wal_storage_engine && make test` |
| **15** | [**RFC 6455 WebSocket AVX2 Unmasker**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/15_websocket_epoll_server/README.md) | RFC 6455 frame header parser & 32-byte/cycle `vpbroadcastd` + `vpxor` payload unmasker | `cd projects/15_websocket_epoll_server && make test` |
| **16** | [**Custom Mini ELF64 Loader**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/16_mini_elf_loader/README.md) | Parses `Elf64_Ehdr`/`Elf64_Phdr`, maps `PT_LOAD` via `sys_mmap` (AVX2), invokes `e_entry` | `cd projects/16_mini_elf_loader && make test` |
| **17** | [**High-Throughput `io_uring` / `epoll` Server**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/17_io_uring_echo_server/README.md) | Probes `sys_io_uring_setup` (425) with non-blocking `epoll` fallback TCP echo | `cd projects/17_io_uring_echo_server && make test` |
| **18** | [**Multi-Core `SO_REUSEPORT` ChaCha20 Server**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/18_multicore_chacha_server/README.md) | Raw `sys_clone` worker threads + `SO_REUSEPORT` `epoll` + SIMD ChaCha20 cipher | `cd projects/18_multicore_chacha_server && make test` |
| **19** | [**Dynamic ELF64 `.so` Linker**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/19_dyn_elf_linker/README.md) | Loads `libguest.so` from disk, parses `DT_SYMTAB`/`DT_STRTAB`, resolves & calls symbol | `cd projects/19_dyn_elf_linker && make test` |
| **20** | [**Expression-to-x86-64 Native JIT**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/20_expr_jit_compiler/README.md) | Compiles RPN/AST arithmetic tokens into executable `RWX` x86-64 machine code | `cd projects/20_expr_jit_compiler && make test` |
| **21** | [**x86-64 Encoder & ModR/M Decoder**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/21_x86_encoder_disasm/README.md) | Encodes `REX.W + Opcode + ModR/M`, executes it, and decodes `mod/reg/rm` fields | `cd projects/21_x86_encoder_disasm && make test` |
| **22** | [**WebAssembly (`\0asm`) Stack VM**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/22_wasm_bytecode_vm/README.md) | Validates `\0asm` v1 header and executes `i32.const`, `i32.add`, `i32.mul` bytecode | `cd projects/22_wasm_bytecode_vm && make test` |
| **23** | [**Pure Assembly HMAC-SHA256**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/23_chacha20_poly1305_hmac/README.md) | RFC 4231 HMAC-SHA256 using BMI2 `rorx` + AVX2 `vpcmpeqb` verification | `cd projects/23_chacha20_poly1305_hmac && make test` |
| **24** | [**LZ77 Sliding-Window Compressor**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/24_lz77_compressor/README.md) | Lossless `<offset, len, lit>` compression + AVX2 bit-exact round-trip check | `cd projects/24_lz77_compressor && make test` |
| **25** | [**4 KB-Page B-Tree Disk DB**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/25_btree_page_db/README.md) | Sorted 4 KB `mmap` (`MAP_SHARED` + `msync`) leaf page with $O(\log N)$ binary search | `cd projects/25_btree_page_db && make test` |
| **26** | [**`epoll` HTTP Reverse Proxy**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/26_http_ws_reverse_proxy/README.md) | Non-blocking `epoll` reverse proxy (`0.0.0.0:8084` -> `127.0.0.1:18084`) | `cd projects/26_http_ws_reverse_proxy && make test` |
| **27** | [**User-Space Fiber Runtime**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/projects/27_avx2_fiber_runtime/README.md) | Zero-syscall M:N cooperative coroutine switcher (`fiber_swap`) vs `ucontext` (~82x faster) | `cd projects/27_avx2_fiber_runtime && make test bench` |

---

## 🗺️ Step-by-Step Curriculum (52 Modules)

### Part I: Core Architecture & Assembly Language Fundamentals

| Module | Topic | Core Takeaways | Code Examples |
|---|---|---|---|
| **01** | [**Fundamentals & Architecture**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/01_fundamentals/README.md) | CPU instruction cycle, Little-Endian byte order, ELF binaries, first 64-bit exit | [`hello_64.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/01_fundamentals/hello_64.asm), [`minimal_exit.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/01_fundamentals/minimal_exit.asm) |
| **02** | [**Registers & Memory Addressing**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/02_registers_and_memory/README.md) | 8/16/32/64-bit subregisters, zero-extension gotcha, `.data` vs `.bss` vs `.rodata`, Base+Index*Scale+Disp addressing | [`addressing_modes.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/02_registers_and_memory/addressing_modes.asm), [`data_sections.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/02_registers_and_memory/data_sections.asm) |
| **03** | [**Arithmetic & Bitwise Logic**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/03_arithmetic_and_logic/README.md) | Addition with carry (`ADC`), signed vs unsigned multiply/divide (`IMUL`/`IDIV`), RFLAGS register (`ZF`, `CF`, `OF`, `SF`) | [`arithmetic.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/03_arithmetic_and_logic/arithmetic.asm), [`bitwise.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/03_arithmetic_and_logic/bitwise.asm) |
| **04** | [**Control Flow & Branching**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/04_control_flow/README.md) | `CMP`, `TEST`, signed (`JG`/`JL`) vs unsigned (`JA`/`JB`) conditional jumps, `if-else` chains, `for`/`while` loops | [`branches.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/04_control_flow/branches.asm), [`loop_sum.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/04_control_flow/loop_sum.asm) |
| **05** | [**Call Stack & Functions (ABI)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/05_stack_and_functions/README.md) | System V AMD64 ABI, register argument passing order, callee-saved registers, stack frames (`RBP`/`RSP`), 16-byte alignment | [`function_call.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/05_stack_and_functions/function_call.asm), [`stack_frame.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/05_stack_and_functions/stack_frame.asm) |
| **06** | [**Linux System Calls**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/06_system_calls/README.md) | 64-bit `syscall` vs 32-bit `int 0x80`, file descriptors, reading stdin, writing stdout/stderr, opening/closing files on disk | [`user_input.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/06_system_calls/user_input.asm), [`cat_file.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/06_system_calls/cat_file.asm) |
| **07** | [**Strings & Memory Blocks**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/07_string_and_arrays/README.md) | Hardware string operations (`MOVSB`, `STOSB`, `SCASB`), `REP` prefix, direction flag (`CLD`/`STD`), in-place string reversal | [`strlen_reverse.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/07_string_and_arrays/strlen_reverse.asm), [`array_sum.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/07_string_and_arrays/array_sum.asm) |
| **08** | [**Debugging with GDB**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/08_debugging_with_gdb/README.md) | GDB TUI assembly layout, single-stepping instructions (`si`/`ni`), inspecting CPU registers and flags, examining memory (`x/gx`) | [`debug_target.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/08_debugging_with_gdb/debug_target.asm) |

---

### Part II: Systems Programming, Networking, Graphics & Protocols

| Module | Topic | Core Takeaways | Code Examples |
|---|---|---|---|
| **09** | [**Virtual Memory & `mmap`**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/09_memory_management_mmap/README.md) | 4KB virtual pages, MMU translation, page protection, raw anonymous `sys_mmap` (9) and `sys_munmap` (11) custom allocator | [`mmap_allocator.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/09_memory_management_mmap/mmap_allocator.asm) |
| **10** | [**Processes & IPC**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/10_process_and_ipc/README.md) | Multitasking, process cloning (`sys_fork` 57), Copy-on-Write, kernel pipe buffer ring (`sys_pipe` 22), parent-child synchronization (`sys_wait4` 61) | [`fork_pipe_ipc.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/10_process_and_ipc/fork_pipe_ipc.asm) |
| **11** | [**Raw Sockets & TCP/IP Networking**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/11_socket_networking/README.md) | Network Big-Endian byte swap (`htons`), socket lifecycle: `socket`(41) $\to$ `bind`(49) $\to$ `listen`(50) $\to$ `accept`(43) $\to$ `write`/`close`, HTTP/1.1 response streaming | [`tcp_webserver.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/11_socket_networking/tcp_webserver.asm) |
| **12** | [**Framebuffer & Graphics**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/12_framebuffer_and_graphics/README.md) | Linear VRAM buffer mapping, pixel address math $(Y \times \text{Width} + X) \times \text{BPP}$, raw 24-bit RGB rasterizer, Netpbm PPM graphics generator | [`render_pattern.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/12_framebuffer_and_graphics/render_pattern.asm) |
| **13** | [**Data Encoding & Protocols**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/13_file_transfer_protocols/README.md) | Binary-to-ASCII serialization for network transmission, 24-bit to 4x6-bit Base64 encoding with padding handling | [`base64_encoder.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/13_file_transfer_protocols/base64_encoder.asm) |
| **14** | [**Bare-Metal OS & Bootloader**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/14_baremetal_os_bootloader/README.md) | x86 power-on sequence, 16-bit Real Mode (`CS:IP`), BIOS boot sector at `0x7C00`, `0xAA55` magic signature, BIOS Teletype `int 0x10`, hardware halt | [`bootloader.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/14_baremetal_os_bootloader/bootloader.asm) |

---

### Part III: High-Performance Computing, Security & Hardware Internals

| Module | Topic | Core Takeaways | Code Examples |
|---|---|---|---|
| **15** | [**SIMD & AVX2 Vectorization**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/15_simd_avx_vectorization/README.md) | Vector Math, 256-bit `YMM` registers, packed integer addition (`vpaddd`), `vmovdqu`, `vzeroupper` | [`avx2_vector_add.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/15_simd_avx_vectorization/avx2_vector_add.asm) |
| **16** | [**Concurrency & Hardware Atomics**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/16_concurrency_and_atomics/README.md) | Multi-Core Hardware, cache lines, bus locking, `LOCK CMPXCHG` (CAS), `LOCK XADD`, hardware spinlocks | [`atomic_spinlock.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/16_concurrency_and_atomics/atomic_spinlock.asm) |
| **17** | [**C & Python FFI Interoperability**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/17_c_and_python_interop/README.md) | Cross-Language FFI, dynamic shared objects (`.so`), calling assembly math kernels from C and Python (`ctypes`) | [`asm_math.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/17_c_and_python_interop/asm_math.asm), [`test_c.c`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/17_c_and_python_interop/test_c.c), [`test_py.py`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/17_c_and_python_interop/test_py.py) |
| **18** | [**Cryptography & Hashing**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/18_cryptography_and_hashing/README.md) | Crypto Primitives, DJB2 hash algorithm, bit shift-and-add (`hash * 33 ^ char`), 64-bit hex formatter | [`hash_algorithms.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/18_cryptography_and_hashing/hash_algorithms.asm) |
| **19** | [**ELF Internals & Linkers**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/19_elf_internals_and_linking/README.md) | Binary Structure, `Elf64_Ehdr`, `0x7F 'E' 'L' 'F'`, program segments (`PT_LOAD`), self-inspection via `/proc/self/exe` | [`elf_inspector.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/19_elf_internals_and_linking/elf_inspector.asm) |
| **20** | [**Cross-Architecture (ARM64 & RISC-V)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/20_arm64_and_riscv_cross_arch/README.md) | Multi-Architecture, CISC vs RISC, fixed 32-bit instructions, register comparisons (`X0`..`X30`, `A0`..`A7`), `svc #0` vs `ecall` | [`arm64_sample.s`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/20_arm64_and_riscv_cross_arch/arm64_sample.s), [`riscv_sample.s`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/20_arm64_and_riscv_cross_arch/riscv_sample.s) |
| **21** | [**Audio & Sound Synthesis**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/21_audio_and_sound_synthesis/README.md) | Digital Signal Proc, 44-byte RIFF/WAVE header, 8kHz 8-bit unsigned PCM synthesis, 440Hz concert pitch square wave | [`synth_audio.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/21_audio_and_sound_synthesis/synth_audio.asm) |
| **22** | [**Binary Security & Anti-Debugging**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/22_binary_security_foundations/README.md) | Security Research, Position-Independent Code (PIC), stack string injection, anti-debugging via `sys_ptrace` (101) | [`shellcode_demo.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/22_binary_security_foundations/shellcode_demo.asm) |

---

### Part IV: Hardware Telemetry, OS Signals, Math & Systems Mastery

| Module | Topic | Core Takeaways | Code Examples |
|---|---|---|---|
| **23** | [**CPU Telemetry & Benchmarking**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/23_cpu_telemetry_and_benchmarking/README.md) | Hardware Telemetry, `CPUID` vendor string extraction (`GenuineIntel`/`AuthenticAMD`), `RDTSC`/`RDTSCP` cycle latency benchmarking | [`cpu_telemetry.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/23_cpu_telemetry_and_benchmarking/cpu_telemetry.asm) |
| **24** | [**Linux Signals & Exceptions**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/24_linux_signals_and_exceptions/README.md) | OS Interrupts, asynchronous signals, `sys_rt_sigaction` (13), signal context, `sys_rt_sigreturn` (15) trampoline | [`signal_handler.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/24_linux_signals_and_exceptions/signal_handler.asm) |
| **25** | [**x87 FPU Floating-Point Math**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/25_x87_fpu_floating_point/README.md) | FPU Stack, 80-bit IEEE-754 precision, `ST(0)` stack, `fsqrt`, `fldpi`, `fsin`, fixed-point ASCII formatting | [`fpu_math.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/25_x87_fpu_floating_point/fpu_math.asm) |
| **26** | [**Terminal Graphics & Raw I/O**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/26_terminal_graphics_and_raw_io/README.md) | Direct TTY Control, canonical vs raw terminal mode, ANSI escape sequences (colors, cursor positioning, screen clears) | [`ansi_canvas.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/26_terminal_graphics_and_raw_io/ansi_canvas.asm) |
| **27** | [**Minimalist ELF Golfing**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/27_minimal_elf_golfing/README.md) | Binary Optimization, handcrafted 127-byte executable, raw `nasm -f bin`, ELF header + Program header overlap, zero compiler bloat | [`tiny_golf.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/27_minimal_elf_golfing/tiny_golf.asm) |
| **28** | [**Kernel Timers & Nanosleep**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/28_kernel_timers_and_nanosleep/README.md) | OS Scheduling, scheduler yielding vs busy spinning, `struct timespec` (sec & nsec), `sys_nanosleep` (35) | [`precise_sleep.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/28_kernel_timers_and_nanosleep/precise_sleep.asm) |
| **29** | [**High-Concurrency `epoll` I/O**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/29_epoll_asynchronous_io/README.md) | Event-Driven Async I/O, $O(1)$ event notifications, `sys_epoll_create1` (291), `sys_epoll_ctl` (233), `sys_epoll_wait` (232), non-blocking TCP | [`epoll_server.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/29_epoll_asynchronous_io/epoll_server.asm) |
| **30** | [**Linux Seccomp Sandboxing**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/30_linux_seccomp_bpf_sandbox/README.md) | Kernel Security, process privilege restriction, `sys_prctl` (157), `PR_SET_NO_NEW_PRIVS`, `PR_SET_SECCOMP`, Strict Seccomp mode | [`seccomp_sandbox.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/30_linux_seccomp_bpf_sandbox/seccomp_sandbox.asm) |

---

### Part V: Kernel Subsystems, Lock-Free Concurrency & Dynamic Execution

| Module | Topic | Core Takeaways | Code Examples |
|---|---|---|---|
| **31** | [**Native Multithreading with `sys_clone`**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/31_multithreading_raw_clone/README.md) | Kernel threads, `sys_clone` (56), `CLONE_VM`, top-of-stack alignment via `mmap`, atomic coordination | [`raw_threads.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/31_multithreading_raw_clone/raw_threads.asm) |
| **32** | [**Hardware Virtualization & Hypervisor Detection**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/32_hardware_virtualization_detection/README.md) | Hypervisor present bit (`CPUID.1:ECX[31]`), signature extraction (`0x40000000`), Intel VT-x & AMD-V | [`vm_detect.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/32_hardware_virtualization_detection/vm_detect.asm) |
| **33** | [**Custom Heap Allocator with `sys_brk`**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/33_heap_allocator_sys_brk/README.md) | Process program break (`sys_brk` 12), chunk metadata headers, `asm_malloc`, `asm_free`, block reuse | [`heap_allocator.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/33_heap_allocator_sys_brk/heap_allocator.asm) |
| **34** | [**Hardware Port I/O & CMOS RTC**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/34_hardware_port_io_cmos_rtc/README.md) | 16-bit PMIO port space, `IN`/`OUT`, `sys_ioperm` (173), CMOS ports `0x70`/`0x71`, BCD decoding | [`cmos_rtc.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/34_hardware_port_io_cmos_rtc/cmos_rtc.asm) |
| **35** | [**Linux Futex Low-Latency Mutex**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/35_linux_futex_low_latency_mutex/README.md) | `sys_futex` (202), `FUTEX_WAIT`, `FUTEX_WAKE`, atomic fast-path (0 syscalls), kernel wait queue | [`futex_mutex.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/35_linux_futex_low_latency_mutex/futex_mutex.asm) |
| **36** | [**Linux Kernel Inotify Watcher**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/36_inotify_file_system_watcher/README.md) | `sys_inotify_init1` (294), `sys_inotify_add_watch` (254), `IN_CREATE`, binary `inotify_event` parsing | [`inotify_watcher.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/36_inotify_file_system_watcher/inotify_watcher.asm) |
| **37** | [**Hardware Performance Counters (`perf`)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/37_kernel_hardware_performance_counters/README.md) | `sys_perf_event_open` (298), hardware CPU cycles, instructions retired, IPC, `sys_ioctl` control | [`perf_counters.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/37_kernel_hardware_performance_counters/perf_counters.asm) |
| **38** | [**Modern Linux `io_uring` Async I/O**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/38_linux_io_uring_async_io/README.md) | `sys_io_uring_setup` (425), `sys_io_uring_enter` (426), memory-mapped SQ/CQ rings, `IORING_OP_WRITE` | [`io_uring_demo.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/38_linux_io_uring_async_io/io_uring_demo.asm) |
| **39** | [**Lock-Free SPSC Ring Buffer**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/39_lockfree_spsc_ring_buffer/README.md) | Zero-mutex SPSC circular queue, `align 64` false-sharing prevention, x86-64 TSO ordering, `pause` | [`spsc_ring.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/39_lockfree_spsc_ring_buffer/spsc_ring.asm) |
| **40** | [**Anonymous In-Memory Execution**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/40_anonymous_memfd_execution/README.md) | `sys_memfd_create` (319), `sys_execveat` (322) with `AT_EMPTY_PATH`, file sealing, embedded ELF | [`memfd_exec.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/40_anonymous_memfd_execution/memfd_exec.asm) |
| **41** | [**Process Tracing & Syscall Interception**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/41_linux_ptrace_process_tracer/README.md) | `sys_ptrace` (101), `PTRACE_TRACEME`, `PTRACE_GETREGS`, `PTRACE_SINGLESTEP`, `PTRACE_SYSCALL` | [`ptrace_tracer.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/41_linux_ptrace_process_tracer/ptrace_tracer.asm) |
| **42** | [**Hardware AES-NI & AVX2 FMA**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/42_aes_ni_and_avx2_fma/README.md) | NIST FIPS-197 `aesenc`/`aesenclast`/`aeskeygenassist` + `vfmadd231ps` | [`aes_fma_opt.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/42_aes_ni_and_avx2_fma/aes_fma_opt.asm) |
| **43** | [**AVX-512 `ZMM` & `k1..k7` Opmasks**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/43_avx512_masking_and_zmm/README.md) | EVEX 512-bit `{k1}{z}` zero-masking with `CPUID` AVX2 fallback | [`avx512_demo_opt.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/43_avx512_masking_and_zmm/avx512_demo_opt.asm) |
| **44** | [**Bare-Metal 64-Bit Long Mode & Paging**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/44_baremetal_long_mode_paging/README.md) | 512B MBR Real Mode -> Protected Mode -> 4-level PML4/PDPT/PD -> Long Mode | [`long_mode_boot.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/44_baremetal_long_mode_paging/long_mode_boot.asm) |
| **45** | [**eBPF & Seccomp-BPF Bytecode**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/45_ebpf_and_seccomp_bpf/README.md) | 64-bit eBPF instruction packing & in-process eBPF VM | [`bpf_encode_opt.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/45_ebpf_and_seccomp_bpf/bpf_encode_opt.asm) |
| **46** | [**ARM64 & RISC-V QEMU Labs**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/46_arm64_riscv_qemu_labs/README.md) | Runnable `aarch64` & `riscv64` ELF binaries verified in QEMU | [`arm64_lab.s`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/46_arm64_riscv_qemu_labs/arm64_lab.s) |
| **47** | [**ChaCha20 Stream Cipher (Scalar vs. SIMD)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/47_chacha20_poly1305_aead/README.md) | 20-round RFC 8439 ChaCha20 quarter-round in scalar vs. 4-column SSE/AVX SIMD | [`chacha20_opt.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/47_chacha20_poly1305_aead/chacha20_opt.asm) |
| **48** | [**ARM64 & RISC-V Base64 Encoder**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/48_arm64_riscv_sha256_base64/README.md) | Full `aarch64` & `riscv64` RFC 4648 Base64 encoders verified in QEMU | [`arm64_base64.s`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/48_arm64_riscv_sha256_base64/arm64_base64.s) |
| **49** | [**64-Bit Kernel Shell & Scheduler**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/49_kernel64_shell_scheduler/README.md) | Bootable 64-bit Long-Mode kernel in QEMU with PIT, UART & context switch | [`kernel64_shell.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/49_kernel64_shell_scheduler/kernel64_shell.asm) |
| **50** | [**UEFI 64-Bit PE32+ Bootloader**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/50_uefi_pe32plus_bootloader/README.md) | Handcrafted PE32+ (`0x020B`) `BOOTX64.EFI` application in pure NASM | [`bootx64.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/50_uefi_pe32plus_bootloader/bootx64.asm) |
| **51** | [**Mini-Strace (`ptrace` Interceptor)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/51_ptrace_strace_seccomp/README.md) | `PTRACE_SYSCALL` + `PTRACE_GETREGS` child syscall interceptor | [`mini_strace_opt.asm`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/51_ptrace_strace_seccomp/mini_strace_opt.asm) |
| **52** | [**ARM64 NEON & RISC-V SHA-256**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/52_arm64_neon_riscv_sha256/README.md) | AArch64 NEON `v0.4s` vector add & RV64I SHA-256 compression in QEMU | [`arm64_neon_add.s`](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/tutorials/52_arm64_neon_riscv_sha256/arm64_neon_add.s) |

---

## 📖 Reference Library & Cheat Sheets

- 📑 [**Complete Instruction Reference**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/reference/instructions.md): Data movement, arithmetic, logic, jumps, and block string instructions.
- ⚡ [**x86-64 Architecture & Register Reference**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/reference/registers.md): Subregister bit slices, scratch vs callee-saved registers, RFLAGS bits.
- 🐧 [**Linux Syscall Reference (64-bit vs 32-bit)**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/reference/syscalls.md): Syscall numbers, register arguments, error code conventions.
- 🚀 [**SIMD, AES-NI, SHA-NI & AVX-512 Reference**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/reference/simd.md): `XMM`/`YMM`/`ZMM` register layout, instruction cheat sheet, and `CPUID` feature bitmasks.
- 🏛️ [**System Architecture & Mermaid Diagrams**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/ARCHITECTURE.md): Curriculum progression, `lib/` dependency graph, and QEMU 64-bit boot flow.
- 📊 [**Automated Benchmark & ELF Size Report**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/docs/BENCHMARKS.md): `unopt` vs `AVX2 opt` vs `gcc -O3` latency and `.text`/`.data`/`.bss` sizes (`make bench-report`).
- 🐞 [**GDB Assembly Cheat Sheet**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/cheatsheets/gdb_assembly.md): Instruction stepping, watchpoints, register modification, memory examination.
- 🔄 [**NASM vs GAS Rosetta Stone**](file:///home/deepak/OPENSOURCE/ASSEMBLY_FOUNDATIONS/cheatsheets/nasm_vs_gas.md): Intel vs AT&T syntax cross-reference.

---

## 📂 Repository Structure

```text
ASSEMBLY_FOUNDATIONS/
├── Makefile                               # Universal build, test, and debug runner
├── ROADMAP.md                             # Complete curriculum overview & learning progression
├── readme.md                              # Main documentation hub
├── docs/reference/                        # Architecture & syscall encyclopedias
├── cheatsheets/                           # GDB & Syntax quick-reference guides
├── projects/                              # Full-Scale Standalone Assembly Projects
│   ├── 01_interactive_snake_game/         # Terminal Snake game with raw IO & ANSI graphics
│   ├── 02_http_server_daemon/             # Multi-client HTTP daemon with routing & JSON
│   ├── 03_wav_audio_generator/            # 16-bit stereo polyphonic WAV audio synthesizer
│   ├── 04_raytracer_ppm/                  # 3D sphere raytracer with diffuse light shading
│   ├── 05_base64_file_converter/          # Stream-buffered binary-to-Base64 CLI converter
│   ├── 06_sha256_hasher/                  # NIST FIPS 180-4 SHA-256 cryptographic hasher CLI
│   ├── 07_mmap_key_value_store/           # Zero-copy disk-persistent memory-mapped binary KV database
│   ├── 08_json_parser/                    # Streaming RFC 8259-compliant JSON tokenizer & AST parser
│   ├── 09_chip8_emulator/                 # Complete CHIP-8 virtual machine & CPU interpreter
│   ├── 10_dns_client/                     # RFC 1035 UDP DNS resolver CLI (8.8.8.8) & packet decoder
│   ├── 11_tar_archiver/                   # POSIX ustar tar archive creator & extractor CLI
│   └── 12_brainfuck_jit/                  # Dynamic x86-64 machine code JIT compiler & optimizer
├── tutorials/
│   ├── 01_fundamentals/                   # CPU execution cycle, minimal exit, hello world
│   ├── 02_registers_and_memory/           # Addressing modes, .data, .bss, .rodata
│   ├── 03_arithmetic_and_logic/           # ADC/SBB, IMUL/IDIV, bitwise, RFLAGS
│   ├── 04_control_flow/                   # Branches, jumps, loops
│   ├── 05_stack_and_functions/            # Stack frames, ABI calling conventions
│   ├── 06_system_calls/                   # stdin/stdout, file I/O (open/read/close)
│   ├── 07_string_and_arrays/              # REP MOVSB/STOSB, strlen, in-place reverse
│   ├── 08_debugging_with_gdb/             # Step-by-step target for GDB
│   ├── 09_memory_management_mmap/         # Virtual memory, pages, raw mmap/munmap allocator
│   ├── 10_process_and_ipc/                # fork(), multitasking, kernel pipe ring buffer
│   ├── 11_socket_networking/              # TCP socket lifecycle, standalone HTTP web server
│   ├── 12_framebuffer_and_graphics/       # VRAM pixel math, 24-bit RGB fractal image generator
│   ├── 13_file_transfer_protocols/        # Binary serialization & Base64 stream encoder
│   ├── 14_baremetal_os_bootloader/        # 16-bit Real Mode MBR boot sector (loads at 0x7C00)
│   ├── 15_simd_avx_vectorization/         # AVX2 256-bit SIMD vector addition
│   ├── 16_concurrency_and_atomics/        # LOCK CMPXCHG hardware spinlocks & atomic math
│   ├── 17_c_and_python_interop/           # Shared object (.so) linking with C and Python ctypes
│   ├── 18_cryptography_and_hashing/       # DJB2 & FNV hash functions, hex serialization
│   ├── 19_elf_internals_and_linking/      # ELF-64 header parsing and /proc/self/exe introspection
│   ├── 20_arm64_and_riscv_cross_arch/     # CISC vs RISC (x86-64 vs ARM64 vs RISC-V)
│   ├── 21_audio_and_sound_synthesis/      # Raw PCM audio generator & 44-byte WAV header builder
│   ├── 22_binary_security_foundations/    # Shellcoding, PIC stack strings, ptrace anti-debugging
│   ├── 23_cpu_telemetry_and_benchmarking/ # CPUID vendor interrogation & RDTSC cycle latency timer
│   ├── 24_linux_signals_and_exceptions/   # Asynchronous signal handling (rt_sigaction & restorer)
│   ├── 25_x87_fpu_floating_point/         # 80-bit x87 FPU stack, trigonometry (sin/cos), fsqrt
│   ├── 26_terminal_graphics_and_raw_io/   # Direct ANSI escape sequence terminal canvas & colors
│   ├── 27_minimal_elf_golfing/            # Handcrafted 127-byte legal Linux ELF executable
│   ├── 28_kernel_timers_and_nanosleep/    # High-resolution cooperative sleep via sys_nanosleep
│   ├── 29_epoll_asynchronous_io/          # Event-driven TCP echo server with O(1) epoll
│   ├── 30_linux_seccomp_bpf_sandbox/      # Linux Seccomp & PR_SET_NO_NEW_PRIVS syscall lockdown
│   ├── 31_multithreading_raw_clone/       # Native threads via sys_clone, user stacks & atomics
│   ├── 32_hardware_virtualization_detection/ # CPUID hypervisor bit, vendor signature & VT-x/SVM
│   ├── 33_heap_allocator_sys_brk/         # Custom malloc/free heap allocator via sys_brk
│   ├── 34_hardware_port_io_cmos_rtc/      # Hardware port I/O (IN/OUT), sys_ioperm & CMOS clock
│   ├── 35_linux_futex_low_latency_mutex/  # Fast userspace mutex (sys_futex), atomic fast-path
│   ├── 36_inotify_file_system_watcher/    # Linux inotify file monitoring & binary struct parsing
│   ├── 37_kernel_hardware_performance_counters/ # CPU PMU cycles, instructions retired & IPC
│   ├── 38_linux_io_uring_async_io/        # Modern Linux io_uring asynchronous I/O subsystem
│   ├── 39_lockfree_spsc_ring_buffer/      # Zero-mutex lock-free SPSC circular ring buffer queue
│   ├── 40_anonymous_memfd_execution/      # In-memory execution via sys_memfd_create & sys_execveat
│   └── 41_linux_ptrace_process_tracer/    # Process tracing, register inspection & syscall traps
├── gas/                                   # Legacy GNU Assembler snippets
└── X86_ASSEMBLY/                          # Legacy 32-bit x86 experimental snippets
```