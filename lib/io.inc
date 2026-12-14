; ==============================================================================
; lib/io.inc — Shared Zero-Libc Linux x86-64 I/O, Syscall & RDTSC Macros
; ==============================================================================
%ifndef LIB_IO_INC
%define LIB_IO_INC

%define SYS_READ      0
%define SYS_WRITE     1
%define SYS_OPEN      2
%define SYS_CLOSE     3
%define SYS_FSTAT     5
%define SYS_MMAP      9
%define SYS_MUNMAP    11
%define SYS_BRK       12
%define SYS_IOCTL     16
%define SYS_NANOSLEEP 35
%define SYS_CLONE     56
%define SYS_FORK      57
%define SYS_EXIT      60
%define SYS_FSYNC     74
%define SYS_FTRUNCATE 77

%define STDIN         0
%define STDOUT        1
%define STDERR        2

%macro EXIT_CODE 1
    mov eax, SYS_EXIT
    mov edi, %1
    syscall
%endmacro

%macro WRITE_FD 3
    mov eax, SYS_WRITE
    mov edi, %1
    lea rsi, [%2]
    mov rdx, %3
    syscall
%endmacro

%macro RDTSC_START 0
    xor eax, eax
    cpuid
    rdtsc
    shl rdx, 32
    or  rax, rdx
%endmacro

%macro RDTSC_END 0
    rdtscp
    shl rdx, 32
    or  rax, rdx
    push rax
    xor eax, eax
    cpuid
    pop rax
%endmacro

%endif
