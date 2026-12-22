; ==============================================================================
; lib/io.inc — Shared Zero-Libc Linux x86-64 I/O, Syscall & RDTSC Macros
; ==============================================================================
;
; CPU EXECUTION VISUAL: SYSCALL RING-3 -> RING-0 TRANSITION & RDTSC PIPELINE
; ------------------------------------------------------------------------------
;   User Space (Ring 3)                 Kernel Space (Ring 0)
;   ┌─────────────────────────────┐     ┌──────────────────────────────────┐
;   │ RAX = syscall # (0..335)    │     │ CPU saves RIP -> RCX             │
;   │ RDI = arg1, RSI = arg2      │────▶│ CPU saves RFLAGS -> R11          │
;   │ RDX = arg3, R10 = arg4      │     │ Jumps to MSR_LSTAR (entry_SYSCALL│
;   │ R8  = arg5, R9  = arg6      │     │ Executes sys_read/write/exit...  │
;   │ Execute: syscall            │◀────│ sysretq restores RIP/RFLAGS, RAX │
;   └─────────────────────────────┘     └──────────────────────────────────┘
;
;   Out-of-Order (OoO) Cycle Timing (RDTSC_START / RDTSC_END):
;   [Prior Ops] ─▶ cpuid (serializes OoO pipeline) ─▶ rdtsc ─▶ [Code] ─▶ rdtscp
;                                                                        (waits for retirement)
; ==============================================================================
%ifndef LIB_IO_INC
%define LIB_IO_INC

; Linux x86-64 syscall numbers passed in RAX before `syscall`
%define SYS_READ      0     ; sys_read(fd, buf, count)
%define SYS_WRITE     1     ; sys_write(fd, buf, count)
%define SYS_OPEN      2     ; sys_open(pathname, flags, mode)
%define SYS_CLOSE     3     ; sys_close(fd)
%define SYS_FSTAT     5     ; sys_fstat(fd, statbuf)
%define SYS_MMAP      9     ; sys_mmap(addr, len, prot, flags, fd, off)
%define SYS_MUNMAP    11    ; sys_munmap(addr, len)
%define SYS_BRK       12    ; sys_brk(addr)
%define SYS_IOCTL     16    ; sys_ioctl(fd, request, ...)
%define SYS_NANOSLEEP 35    ; sys_nanosleep(req, rem)
%define SYS_CLONE     56    ; sys_clone(flags, stack, ptid, ctid, tls)
%define SYS_FORK      57    ; sys_fork()
%define SYS_EXIT      60    ; sys_exit(status)
%define SYS_FSYNC     74    ; sys_fsync(fd)
%define SYS_FTRUNCATE 77    ; sys_ftruncate(fd, length)

; Standard POSIX file descriptors (kernel fd table indices 0, 1, 2)
%define STDIN         0
%define STDOUT        1
%define STDERR        2

; Terminate process immediately via Ring-0 exit syscall.
; Clobbers: RAX, RDI, RCX, R11 (kernel never returns).
%macro EXIT_CODE 1
    mov eax, SYS_EXIT   ; Zero-extends 60 into RAX (upper 32 bits cleared)
    mov edi, %1         ; First syscall argument: exit status code in EDI/RDI
    syscall             ; Trap to kernel; process is terminated
%endmacro

; Write %3 bytes from memory address %2 to file descriptor %1.
; Clobbers: RAX (returns bytes written or -errno), RDI, RSI, RDX, RCX, R11.
%macro WRITE_FD 3
    mov eax, SYS_WRITE  ; Syscall #1 (sys_write) -> RAX
    mov edi, %1         ; arg1 (RDI) = file descriptor
    lea rsi, [%2]       ; arg2 (RSI) = effective address of buffer (RIP-relative or reg)
    mov rdx, %3         ; arg3 (RDX) = byte count
    syscall             ; CPU switches Ring 3 -> Ring 0; returns count in RAX
%endmacro

; Serialized cycle-counter start snapshot -> 64-bit TSC in RAX.
; Clobbers: RAX, RBX, RCX, RDX (cpuid writes vendor/feature info into all 4).
%macro RDTSC_START 0
    xor eax, eax        ; Subleaf 0 for CPUID (zeroes RAX)
    cpuid               ; Serializing barrier: drains all older instructions in ROB
    rdtsc               ; Reads 64-bit Time Stamp Counter -> EDX(high32):EAX(low32)
    shl rdx, 32         ; Shift upper 32 bits into bits 63..32 of RDX
    or  rax, rdx        ; Combine EDX:EAX into full 64-bit timestamp in RAX
%endmacro

; Serialized cycle-counter end snapshot -> 64-bit TSC in RAX.
; Clobbers: RAX, RBX, RCX, RDX (rdtscp also writes IA32_TSC_AUX into ECX).
%macro RDTSC_END 0
    rdtscp              ; Waits for all prior instructions to retire before reading TSC
    shl rdx, 32         ; Shift upper 32 bits of TSC into RDX[63:32]
    or  rax, rdx        ; Combine into 64-bit timestamp in RAX
    push rax            ; Preserve 64-bit TSC on stack across CPUID
    xor eax, eax        ; Subleaf 0 for CPUID
    cpuid               ; Prevent subsequent instructions from speculating above RDTSCP
    pop rax             ; Restore 64-bit TSC into RAX
%endmacro

%endif
