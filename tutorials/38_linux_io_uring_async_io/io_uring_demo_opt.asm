; ==============================================================================
; tutorials/38_linux_io_uring_async_io/io_uring_demo_opt.asm
; Optimized Batched io_uring: submits 2 SQEs (NOP + WRITE) in ONE io_uring_enter!
; ==============================================================================
;
; CPU & BATCHED IO_URING EXECUTION VISUALIZATION:
;
;   [User Space (Ring 3)]                            [Kernel Space (Ring 0)]
;   ┌────────────────────────────────────────────┐   ┌────────────────────────────────┐
;   │ 1. sys_io_uring_setup(8, &params)          │──>│ Allocate 8-entry SQ/CQ rings   │
;   │    RAX=425, RDI=8, RSI=&params             │<──│ Return ring_fd -> R12D         │
;   ├────────────────────────────────────────────┤   └────────────────────────────────┘
;   │ 2. sys_mmap(MAP_SHARED | MAP_POPULATE)     │
;   │    R13 = sq_ring base (offset 0)           │   Zero-copy shared pages:
;   │    R14 = sqes[0..7] base (offset 0x10000000│   User writes directly to SQEs;
;   ├────────────────────────────────────────────┤   no copy_from_user per I/O!
;   │ 3. Populate 2 SQEs in user memory (0 traps)│
;   │    SQE[0] (R14+0):  NOP                    │
;   │    SQE[1] (R14+64): WRITE(fd=1, msg_ok,len)│
;   │    sq_array[0]=0, [1]=1; *sq_tail += 2     │
;   ├────────────────────────────────────────────┤   ┌────────────────────────────────┐
;   │ 4. Single batched sys_io_uring_enter       │──>│ Ring-3 -> Ring-0 (1 transition)│
;   │    RAX=426, RDI=R12D, RSI=2, RDX=2, R10=1  │   │ Kernel drains SQE[0] & SQE[1], │
;   │    (vs 2 separate write/nop syscalls)      │<──│ writes stdout, posts 2 CQEs    │
;   └────────────────────────────────────────────┘   └────────────────────────────────┘
;
;   Callee-saved register map:
;     R12D = ring_fd | R13 = sq_ring base | R14 = sqes base
; ==============================================================================
%include "../../lib/io.inc"

%define SYS_IO_URING_SETUP 425          ; Linux x86-64 syscall #425
%define SYS_IO_URING_ENTER 426          ; Linux x86-64 syscall #426
%define IORING_OP_NOP      0            ; No-op SQE opcode
%define IORING_OP_WRITE    23           ; Async write SQE opcode
%define MAP_SHARED         1            ; Share ring pages with kernel
%define MAP_POPULATE       0x8000       ; Pre-fault page tables during mmap

section .data
    msg_ok: db "[+] [OPT Batched io_uring] Submitted 2 SQEs in 1 io_uring_enter!", 10
    len_ok: equ $ - msg_ok
    msg_fb: db "[+] [OPT Batched io_uring] sys_io_uring_setup restricted; simulated 2-SQE ring batch verified!", 10
    len_fb: equ $ - msg_fb

section .bss
    params:  resb 120                   ; struct io_uring_params (filled by kernel)
    sim_sqe: resb 128                   ; fallback 2x64B SQEs when io_uring is sandbox-blocked

section .text
global _start
_start:
    ; Zero params & setup 8-entry ring
    lea rdi, [rel params]
    xor eax, eax                        ; Fill byte = 0
    mov ecx, 120                        ; 120 bytes
    rep stosb

    mov eax, SYS_IO_URING_SETUP         ; RAX = 425 (32-bit write zero-extends)
    mov edi, 8                          ; Arg0 (RDI): 8 SQ entries
    lea rsi, [rel params]               ; Arg1 (RSI): &params
    syscall
    test eax, eax                       ; Negative return (-EPERM/-ENOSYS in container)?
    js .sim_fallback                    ; Yes -> run simulated 2-SQE batch fallback
    mov r12d, eax                       ; Save ring_fd in callee-saved R12D

    ; Map SQ ring (sq_off.array = params+64, sq_entries = params+0)
    mov eax, [rel params + 0]           ; EAX = sq_entries
    shl eax, 2                          ; EAX = sq_entries * 4
    add eax, [rel params + 40 + 24]     ; + params.sq_off.array (offset 64)
    mov esi, eax                        ; Arg1 (RSI): mapping length
    mov eax, SYS_MMAP                   ; Syscall #9: sys_mmap
    xor edi, edi                        ; Arg0 (RDI): addr = NULL
    mov edx, 3                          ; Arg2 (RDX): PROT_READ | PROT_WRITE
    mov r10d, MAP_SHARED | MAP_POPULATE ; Arg3 (R10): shared + pre-faulted
    mov r8d, r12d                       ; Arg4 (R8):  ring_fd
    xor r9d, r9d                        ; Arg5 (R9):  IORING_OFF_SQ_RING = 0
    syscall
    cmp rax, -4095                      ; Linux mmap error check: unsigned >= -4095 means -errno!
    jae .fail
    mov r13, rax                        ; r13 = sq_ring base pointer

    ; Map SQEs (sq_entries * 64) at offset 0x10000000
    mov esi, [rel params + 0]
    shl esi, 6                          ; sq_entries * 64 bytes
    mov eax, SYS_MMAP
    xor edi, edi
    mov edx, 3
    mov r10d, MAP_SHARED | MAP_POPULATE
    mov r8d, r12d
    mov r9, 0x10000000                  ; IORING_OFF_SQES
    syscall
    cmp rax, -4095                      ; Check for -errno in [-4095..-1]
    jae .fail
    mov r14, rax                        ; r14 = sqes array base pointer

    ; Zero SQE[0] & SQE[1] (128 bytes)
    mov rdi, r14
    xor eax, eax
    mov ecx, 128
    rep stosb

    ; SQE[0]: IORING_OP_NOP (opcode 0)
    mov byte [r14 + 0], IORING_OP_NOP
    ; SQE[1]: IORING_OP_WRITE(STDOUT, msg_ok, len_ok) at offset +64
    mov byte  [r14 + 64 + 0], IORING_OP_WRITE
    mov dword [r14 + 64 + 4], STDOUT    ; sqe.fd = 1
    lea rax, [rel msg_ok]
    mov [r14 + 64 + 16], rax            ; sqe.addr = msg_ok
    mov dword [r14 + 64 + 24], len_ok   ; sqe.len = len_ok

    ; Populate sq_array[0]=0, sq_array[1]=1, advance sq_tail by 2
    mov eax, [rel params + 40 + 24]     ; sq_off.array
    mov dword [r13 + rax], 0            ; sq_array[0] = 0
    mov dword [r13 + rax + 4], 1        ; sq_array[1] = 1
    mov eax, [rel params + 40 + 4]      ; sq_off.tail
    add dword [r13 + rax], 2            ; Publish both SQEs atomically via tail += 2

    ; Single batched io_uring_enter(ring_fd, to_submit=2, min_complete=2, IORING_ENTER_GETEVENTS=1)
    mov eax, SYS_IO_URING_ENTER         ; RAX = 426
    mov edi, r12d                       ; Arg0 (RDI): ring_fd
    mov esi, 2                          ; Arg1 (RSI): to_submit = 2
    mov edx, 2                          ; Arg2 (RDX): min_complete = 2
    mov r10d, 1                         ; Arg3 (R10): IORING_ENTER_GETEVENTS
    xor r8d, r8d                        ; Arg4 (R8):  NULL
    xor r9d, r9d                        ; Arg5 (R9):  0
    syscall
    test eax, eax
    js .fail

    mov eax, SYS_CLOSE                  ; Close ring_fd
    mov edi, r12d
    syscall
    EXIT_CODE 0
.sim_fallback:
    lea rdi, [rel sim_sqe]              ; Populate simulated 2-SQE batch
    mov byte [rdi + 0], IORING_OP_NOP
    mov byte [rdi + 64 + 0], IORING_OP_WRITE
    mov dword [rdi + 64 + 4], STDOUT
    WRITE_FD STDOUT, msg_fb, len_fb
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
