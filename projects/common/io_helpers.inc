; ==============================================================================
; projects/common/io_helpers.inc
; Shared Zero-Libc Linux x86-64 System V ABI Macros & Helpers
; ==============================================================================
; Byte-by-Byte Syscall Register Map (x86-64 Linux):
;   RAX = Syscall Number (return value on exit; -errno in [-4095..-1])
;   RDI = arg1, RSI = arg2, RDX = arg3, R10 = arg4, R8 = arg5, R9 = arg6
;   Clobbered by `syscall` instruction: RCX (saved RIP), R11 (saved RFLAGS)
; ==============================================================================

%ifndef IO_HELPERS_INC
%define IO_HELPERS_INC

%define SYS_READ    0
%define SYS_WRITE   1
%define SYS_OPEN    2
%define SYS_CLOSE   3
%define SYS_MMAP    9
%define SYS_MUNMAP  11
%define SYS_EXIT    60

%define STDIN       0
%define STDOUT      1
%define STDERR      2

; ------------------------------------------------------------------------------
; Macro: EXIT_CODE code
; Cleanly terminates process with status code in EDI (32-bit zero-extended)
; ------------------------------------------------------------------------------
%macro EXIT_CODE 1
    mov eax, SYS_EXIT
    mov edi, %1
    syscall
%endmacro

; ------------------------------------------------------------------------------
; Macro: WRITE_FD fd, buf, len
; Writes `len` bytes from `buf` to `fd`. Clobbers RAX, RDI, RSI, RDX, RCX, R11.
; ------------------------------------------------------------------------------
%macro WRITE_FD 3
    mov eax, SYS_WRITE
    mov edi, %1
    lea rsi, [%2]
    mov rdx, %3
    syscall
%endmacro

; ------------------------------------------------------------------------------
; Macro: RDTSC_START
; Serializing cycle counter read -> 64-bit cycle timestamp in RAX
; CPUID flushes out-of-order pipeline before RDTSC reads IA32_TIME_STAMP_COUNTER
; ------------------------------------------------------------------------------
%macro RDTSC_START 0
    xor eax, eax
    cpuid
    rdtsc
    shl rdx, 32
    or rax, rdx
%endmacro

; ------------------------------------------------------------------------------
; Macro: RDTSC_END
; RDTSCP waits for prior instructions to retire -> 64-bit cycle timestamp in RAX
; ------------------------------------------------------------------------------
%macro RDTSC_END 0
    rdtscp
    shl rdx, 32
    or rax, rdx
    push rax
    xor eax, eax
    cpuid
    pop rax
%endmacro

%endif
