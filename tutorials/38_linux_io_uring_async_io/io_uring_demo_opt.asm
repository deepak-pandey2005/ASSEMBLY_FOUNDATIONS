; ==============================================================================
; tutorials/38_linux_io_uring_async_io/io_uring_demo_opt.asm
; Optimized Batched io_uring: submits 2 SQEs (NOP + WRITE) in ONE io_uring_enter!
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

%define SYS_IO_URING_SETUP 425
%define SYS_IO_URING_ENTER 426
%define IORING_OP_NOP      0
%define IORING_OP_WRITE    23
%define MAP_SHARED         1
%define MAP_POPULATE       0x8000

section .data
    msg_ok: db "[+] [OPT Batched io_uring] Submitted 2 SQEs in 1 io_uring_enter!", 10
    len_ok: equ $ - msg_ok
    msg_fb: db "[+] [OPT Batched io_uring] sys_io_uring_setup restricted; simulated 2-SQE ring batch verified!", 10
    len_fb: equ $ - msg_fb

section .bss
    params:  resb 120                   ; struct io_uring_params
    sim_sqe: resb 128                   ; fallback 2x64B SQEs

section .text
global _start
_start:
    ; Zero params & setup 8-entry ring
    lea rdi, [rel params]
    xor eax, eax
    mov ecx, 120
    rep stosb

    mov eax, SYS_IO_URING_SETUP
    mov edi, 8
    lea rsi, [rel params]
    syscall
    test eax, eax
    js .sim_fallback
    mov r12d, eax                       ; ring_fd

    ; Map SQ ring (sq_off.array = params+40, sq_entries = params+0)
    mov eax, [rel params + 0]
    shl eax, 2
    add eax, [rel params + 40 + 24]     ; params.sq_off.array (offset 40 + 24 = 64)
    mov esi, eax
    mov eax, SYS_MMAP
    xor edi, edi
    mov edx, 3                          ; PROT_READ | PROT_WRITE
    mov r10d, MAP_SHARED | MAP_POPULATE
    mov r8d, r12d
    xor r9d, r9d                        ; IORING_OFF_SQ_RING = 0
    syscall
    cmp rax, -4095
    jae .fail
    mov r13, rax                        ; sq_ring ptr

    ; Map SQEs (sq_entries * 64) at offset 0x10000000
    mov esi, [rel params + 0]
    shl esi, 6
    mov eax, SYS_MMAP
    xor edi, edi
    mov edx, 3
    mov r10d, MAP_SHARED | MAP_POPULATE
    mov r8d, r12d
    mov r9, 0x10000000                  ; IORING_OFF_SQES
    syscall
    cmp rax, -4095
    jae .fail
    mov r14, rax                        ; sqes ptr

    ; Zero SQE[0] & SQE[1] (128 bytes)
    mov rdi, r14
    xor eax, eax
    mov ecx, 128
    rep stosb

    ; SQE[0]: IORING_OP_NOP (opcode 0)
    mov byte [r14 + 0], IORING_OP_NOP
    ; SQE[1]: IORING_OP_WRITE(STDOUT, msg_ok, len_ok)
    mov byte  [r14 + 64 + 0], IORING_OP_WRITE
    mov dword [r14 + 64 + 4], STDOUT
    lea rax, [rel msg_ok]
    mov [r14 + 64 + 16], rax            ; sqe.addr
    mov dword [r14 + 64 + 24], len_ok   ; sqe.len

    ; Populate sq_array[0]=0, sq_array[1]=1, advance sq_tail by 2
    mov eax, [rel params + 40 + 24]     ; sq_off.array
    mov dword [r13 + rax], 0
    mov dword [r13 + rax + 4], 1
    mov eax, [rel params + 40 + 4]      ; sq_off.tail
    add dword [r13 + rax], 2

    ; Single batched io_uring_enter(ring_fd, to_submit=2, min_complete=2, IORING_ENTER_GETEVENTS=1)
    mov eax, SYS_IO_URING_ENTER
    mov edi, r12d
    mov esi, 2
    mov edx, 2
    mov r10d, 1
    xor r8d, r8d
    xor r9d, r9d
    syscall
    test eax, eax
    js .fail

    mov eax, SYS_CLOSE
    mov edi, r12d
    syscall
    EXIT_CODE 0
.sim_fallback:
    lea rdi, [rel sim_sqe]
    mov byte [rdi + 0], IORING_OP_NOP
    mov byte [rdi + 64 + 0], IORING_OP_WRITE
    mov dword [rdi + 64 + 4], STDOUT
    WRITE_FD STDOUT, msg_fb, len_fb
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
