; ==============================================================================
; Program: cpu_telemetry.asm
; Description: Interrogates CPU using CPUID for vendor string and benchmarks with RDTSC
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <cpuid.h>
; #include <x86intrin.h>
; #include <stdio.h>
; #include <unistd.h>
;
; int main(void) {
;     // 1. Query CPU vendor via CPUID leaf 0
;     unsigned int eax, ebx, ecx, edx;
;     __cpuid(0, eax, ebx, ecx, edx);
;     char vendor[13];
;     *(uint32_t *)&vendor[0] = ebx;
;     *(uint32_t *)&vendor[4] = edx;
;     *(uint32_t *)&vendor[8] = ecx;
;     vendor[12] = '\0';
;     printf("[+] CPU Vendor String: %s\n", vendor);
;
;     // 2. Hardware benchmarking using RDTSC / LFENCE
;     _mm_lfence();
;     uint64_t start = __rdtsc();
;     _mm_lfence();
;
;     volatile uint64_t counter = 0;
;     for (uint64_t i = 0; i < 1000000; i++) {
;         counter++;
;     }
;
;     _mm_lfence();
;     uint64_t end = __rdtsc();
;     _mm_lfence();
;     uint64_t elapsed = end - start;
;
;     write(STDOUT_FILENO, "[+] Benchmarked 1,000,000 iterations cycle latency measured successfully!\n", 75);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (CPUID Leaf 0 & Serialized RDTSC Pipeline):
; ------------------------------------------------------------------------------
;   [1] CPUID Leaf 0 (EAX = 0):
;       +-------+   cpuid    +-----------------------------------------------+
;       | EAX=0 | ---------> | EAX = max basic leaf                          |
;       +-------+ (serializing| EBX = bytes 0..3  ("Genu" / "Auth")          |
;                  barrier!) | EDX = bytes 4..7  ("ineI" / "enti")          |
;                            | ECX = bytes 8..11 ("ntel" / "cAMD")          |
;                            +-----------------------------------------------+
;       Stored sequentially to [vendor_str]: EBX -> EDX -> ECX (12B + '\0')
;
;   [2] Out-of-Order Pipeline & Serialized RDTSC Benchmarking:
;       Without LFENCE, OoO CPU could execute RDTSC *before* workload finishes!
;
;       [ lfence ] ---> Drains all prior instructions; prevents speculative RDTSC
;           |
;           v
;       [ rdtsc  ] ---> Reads 64-bit IA32_TIME_STAMP_COUNTER into EDX:EAX
;           |           (32-bit write zeros upper RDX[63:32] and RAX[63:32])
;           v
;       [ shl rdx, 32 | or rax, rdx ] ---> RAX = 64-bit start timestamp -> R8
;           |
;           v
;       [ .workload: 1,000,000x (inc rbx; dec rcx; jnz .workload) ]
;           |
;           v
;       [ lfence ] -> [ rdtsc ] -> [ shl rdx,32 | or rax,rdx ] -> [ sub rax, r8 ]
;                                                                    |
;                                                           elapsed TSC cycles
; ==============================================================================

section .data
    msg_vendor: db "[+] CPU Vendor String: "
    len_vendor: equ $ - msg_vendor

    msg_bench:  db "[+] Benchmarked 1,000,000 iterations cycle latency measured successfully!", 10
    len_bench:  equ $ - msg_bench

    newline:    db 10

section .bss
    vendor_str: resb 13         ; 12 bytes ASCII vendor ID + 1 null terminator
    cycles_elapsed: resq 1      ; 64-bit storage for measured TSC delta

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. QUERY CPU VENDOR VIA CPUID (Leaf 0)
    ;    Note: CPUID is a serializing instruction; it also clobbers RAX/RBX/RCX/RDX
    ;    (upper 32 bits of each 64-bit GPR are zeroed).
    ; C equivalent: __cpuid(0, eax, ebx, ecx, edx);
    ; --------------------------------------------------------------------------
    xor eax, eax                ; EAX = 0 (CPUID Leaf 0: Basic CPUID Information + Vendor ID)
    cpuid                       ; Returns max leaf in EAX, 12-byte ASCII vendor in EBX, EDX, ECX

    ; Store 12-byte vendor string in hardware-defined order: EBX -> EDX -> ECX
    mov dword [vendor_str], ebx     ; Bytes 0..3 (e.g. "Genu" or "Auth")
    mov dword [vendor_str + 4], edx ; Bytes 4..7 (e.g. "ineI" or "enti")
    mov dword [vendor_str + 8], ecx ; Bytes 8..11 (e.g. "ntel" or "cAMD")
    mov byte  [vendor_str + 12], 0  ; Null terminator

    ; Print Vendor Prefix
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_vendor]       ; RSI = prefix string pointer
    mov rdx, len_vendor         ; RDX = prefix length
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Print Extracted Vendor String (e.g. "GenuineIntel" or "AuthenticAMD")
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [vendor_str]       ; RSI = 12-byte vendor string
    mov rdx, 12                 ; RDX = 12 bytes
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Print Newline
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [newline]          ; RSI = "\n"
    mov rdx, 1                  ; RDX = 1 byte
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; --------------------------------------------------------------------------
    ; 2. HARDWARE BENCHMARKING USING RDTSC
    ; C equivalent: uint64_t start = __rdtsc(); ... uint64_t end = __rdtsc();
    ; --------------------------------------------------------------------------
    lfence                      ; Dispatch-serializing fence: ensures prior ops retire before RDTSC
    rdtsc                       ; Read 64-bit Time-Stamp Counter -> EDX (high 32b), EAX (low 32b)
    shl rdx, 32                 ; Shift high 32 bits into RDX[63:32] (RDX[31:0] becomes 0)
    or  rax, rdx                ; Combine into full 64-bit timestamp in RAX (RAX[63:32] was 0)
    mov r8, rax                 ; Save start TSC timestamp in R8 (not clobbered by loop)

    ; Workload: 1,000,000 loop iterations
    mov rcx, 1000000            ; RCX = 1,000,000 loop counter
    xor rbx, rbx                ; RBX = 0 (accumulator)
.workload:
    inc rbx                     ; Increment RBX (1-cycle ALU op; loop-carried dep on RBX)
    dec rcx                     ; Decrement counter (sets ZF=1 when RCX == 0)
    jnz .workload               ; Macro-op fused with dec rcx: branch if RCX != 0

    ; Read end timestamp (serialize so RDTSC cannot execute speculatively before loop ends)
    lfence                      ; Wait for all .workload instructions to retire
    rdtsc                       ; Read end 64-bit TSC into EDX:EAX
    shl rdx, 32                 ; Position high 32 bits
    or  rax, rdx                ; RAX = full 64-bit end timestamp

    sub rax, r8                 ; RAX = end_tsc - start_tsc (elapsed invariant TSC cycles)
    mov [cycles_elapsed], rax   ; Store elapsed cycles to BSS

    ; Print benchmark confirmation
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_bench]        ; RSI = benchmark message
    mov rdx, len_bench          ; RDX = length
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Exit cleanly
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0
    syscall                     ; Terminate process
