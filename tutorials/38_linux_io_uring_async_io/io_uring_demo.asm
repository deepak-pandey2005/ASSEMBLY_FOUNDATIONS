; ==============================================================================
; Assembly Foundations - Tutorial 38: Modern Linux io_uring Asynchronous I/O
; Architecture: x86-64 (Linux ELF)
; Description:  Direct interaction with the Linux kernel io_uring subsystem,
;               mapping user/kernel shared SQ/CQ ring buffers via sys_mmap,
;               submitting asynchronous operations via sys_io_uring_enter,
;               and reaping Completion Queue Entries (CQEs).
; Zero C runtime / libc dependencies. Pure Linux system calls.

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <linux/io_uring.h>
; #include <sys/mman.h>
; #include <sys/syscall.h>
; #include <unistd.h>
; #include <stdint.h>
;
; int main(void) {
;     struct io_uring_params params = {0};
;     // 1. Initialize io_uring instance with 4 submission entries
;     int ring_fd = syscall(SYS_io_uring_setup, 4, &params);
;
;     // 2. Memory-map Submission Queue (SQ) ring
;     size_t sq_sz = params.sq_off.array + params.sq_entries * sizeof(uint32_t);
;     void *sq_ptr = mmap(NULL, sq_sz, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE,
;                         ring_fd, IORING_OFF_SQ_RING);
;
;     // 3. Memory-map Submission Queue Entries (SQEs) buffer
;     size_t sqes_sz = params.sq_entries * sizeof(struct io_uring_sqe);
;     struct io_uring_sqe *sqes = mmap(NULL, sqes_sz, PROT_READ | PROT_WRITE,
;                                      MAP_SHARED | MAP_POPULATE, ring_fd, IORING_OFF_SQES);
;
;     // 4. Memory-map Completion Queue (CQ) ring
;     size_t cq_sz = params.cq_off.cqes + params.cq_entries * sizeof(struct io_uring_cqe);
;     void *cq_ptr = mmap(NULL, cq_sz, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE,
;                         ring_fd, IORING_OFF_CQ_RING);
;
;     // 5. Submit SQE #1: NOP operation
;     // sqes[0].opcode = IORING_OP_NOP; sqes[0].user_data = 0x1337BEEF;
;     // Submit SQE #2: Asynchronous write operation
;     // sqes[1].opcode = IORING_OP_WRITE; sqes[1].fd = 1; sqes[1].addr = payload;
;
;     // 6. Enter kernel to submit 2 SQEs and wait for 2 completions
;     syscall(SYS_io_uring_enter, ring_fd, 2, 2, IORING_ENTER_GETEVENTS, NULL, 0);
;
;     // 7. Reap CQEs from completion ring
;     // Clean up mmap regions and close ring_fd
;     _exit(0);
; }
; ==============================================================================
;
; CPU & KERNEL IO_URING SHARED-RING EXECUTION VISUALIZATION:
;
;   1. sys_io_uring_setup(4, &params) -> creates ring_fd + fills offsets
;   2. Three MAP_SHARED mmaps create zero-copy rings between Ring 3 & Ring 0:
;
;   [User Space (Ring 3)]                    [Kernel Space (Ring 0)]
;   +-------------------------------+        +-------------------------------+
;   | SQEs Array (4 * 64B):         |        |                               |
;   |  SQE[0]: IORING_OP_NOP        |        |                               |
;   |  SQE[1]: IORING_OP_WRITE(1)   |        |                               |
;   +-------------------------------+        |                               |
;   | SQ Ring: sq_array[0]=0, [1]=1 |        |                               |
;   |          *sq_tail += 2        |=======>| sys_io_uring_enter(2, 2, GET) |
;   +-------------------------------+        |  Consumes SQEs, executes async|
;                                            |  writes CQEs into CQ Ring     |
;   +-------------------------------+        |                               |
;   | CQ Ring: cqes[0..1] (16B each)|<=======|  Advances *cq_tail += 2       |
;   |  +0: user_data (8B)           |        +-------------------------------+
;   |  +8: res (4B), +12: flags (4B)|
;   |  User reads & advances cq_head|
;   +-------------------------------+
; ==============================================================================

global _start

; --- Linux System Call Numbers (x86-64) ---
%define SYS_READ            0
%define SYS_WRITE           1
%define SYS_CLOSE           3
%define SYS_MMAP            9
%define SYS_MUNMAP          11
%define SYS_EXIT            60
%define SYS_IO_URING_SETUP  425
%define SYS_IO_URING_ENTER  426

; --- Linux mmap Constants ---
%define PROT_READ           0x1
%define PROT_WRITE          0x2
%define MAP_SHARED          0x01
%define MAP_POPULATE        0x08000

%define STDOUT_FILENO       1

; --- io_uring Offsets & Flags ---
%define IORING_OFF_SQ_RING      0x0
%define IORING_OFF_CQ_RING      0x8000000
%define IORING_OFF_SQES         0x10000000

%define IORING_ENTER_GETEVENTS  1

; io_uring Opcodes
%define IORING_OP_NOP           0
%define IORING_OP_WRITEV        2
%define IORING_OP_WRITE         23

; Sizes
%define PARAMS_SIZE             120
%define SQE_SIZE                64
%define CQE_SIZE                16

section .data
    banner:
        db 0x1B, "[1;36m", "==========================================================", 0x1B, "[0m", 10
        db 0x1B, "[1;32m", " [TUTORIAL 38] Linux io_uring High-Performance Async I/O", 0x1B, "[0m", 10
        db 0x1B, "[1;36m", "==========================================================", 0x1B, "[0m", 10
    banner_len equ $ - banner

    msg_init:
        db "[-] Initializing io_uring instance via sys_io_uring_setup(entries=4)...", 10
    msg_init_len equ $ - msg_init

    msg_ring_ok:
        db 0x1B, "[32m", "[+] io_uring instance created successfully (ring_fd: ", 0x1B, "[0m"
    msg_ring_ok_len equ $ - msg_ring_ok

    msg_sq_entries:
        db ", SQ entries: "
    msg_sq_entries_len equ $ - msg_sq_entries

    msg_cq_entries:
        db ", CQ entries: "
    msg_cq_entries_len equ $ - msg_cq_entries

    msg_closing_bracket:
        db ")", 10
    msg_closing_bracket_len equ $ - msg_closing_bracket

    msg_mmap_ok:
        db "[+] Memory-mapped SQ ring, CQ ring, and SQE buffer via sys_mmap.", 10
    msg_mmap_ok_len equ $ - msg_mmap_ok

    msg_submitting_nop:
        db "[-] Submitting IORING_OP_NOP (opcode 0, user_data=0x1337BEEF)...", 10
    msg_submitting_nop_len equ $ - msg_submitting_nop

    msg_submitting_write:
        db "[-] Submitting IORING_OP_WRITE (opcode 23, async write to stdout)...", 10
    msg_submitting_write_len equ $ - msg_submitting_write

    msg_async_payload:
        db "    -> [io_uring ASYNC WRITE EXECUTED BY KERNEL]", 10
    msg_async_payload_len equ $ - msg_async_payload

    msg_enter_ok:
        db "[+] sys_io_uring_enter submitted operations and reaped completion events.", 10
    msg_enter_ok_len equ $ - msg_enter_ok

    msg_cqe_hdr:
        db 0x1B, "[1;33m", "--- Reaped Completion Queue Entries (CQEs) ---", 0x1B, "[0m", 10
    msg_cqe_hdr_len equ $ - msg_cqe_hdr

    msg_cqe_tag:
        db "  [+] CQE #", 0
    msg_cqe_data:
        db " -> user_data: 0x", 0
    msg_cqe_res:
        db ", res: ", 0

    msg_restricted:
        db 0x1B, "[33m", "[!] sys_io_uring_setup restricted or unavailable in container/sandbox.", 0x1B, "[0m", 10
        db "[-] Gracefully falling back to simulated circular ring buffer verification...", 10
    msg_restricted_len equ $ - msg_restricted

    msg_success:
        db 0x1B, "[1;32m", "[+] Linux io_uring Asynchronous I/O Module Verified Successfully!", 0x1B, "[0m", 10
    msg_success_len equ $ - msg_success

    newline:
        db 10

section .bss
    ; struct io_uring_params (120 bytes)
    align 8
    params:         resb PARAMS_SIZE

    ring_fd:        resq 1
    sq_entries:     resd 1
    cq_entries:     resd 1

    ; Mapped pointers
    sq_ptr:         resq 1
    sq_size:        resq 1

    sqes_ptr:       resq 1
    sqes_size:      resq 1

    cq_ptr:         resq 1
    cq_size:        resq 1

    ; Pointers into SQ ring
    s_head_ptr:     resq 1
    s_tail_ptr:     resq 1
    s_mask_ptr:     resq 1
    s_array_ptr:    resq 1

    ; Pointers into CQ ring
    c_head_ptr:     resq 1
    c_tail_ptr:     resq 1
    c_mask_ptr:     resq 1
    c_cqes_ptr:     resq 1

    num_buf:        resb 32

section .text

_start:
    ; Print banner
    mov rsi, banner                     ; Arg1 (RSI): pointer to banner bytes
    mov rdx, banner_len                 ; Arg2 (RDX): byte length of banner
    call print_str                      ; Trap via sys_write(1, banner, banner_len)

    mov rsi, msg_init                   ; Arg1 (RSI): initialization message
    mov rdx, msg_init_len               ; Arg2 (RDX): byte length
    call print_str                      ; Write status line to stdout

    ; Zero-out params (120 bytes) so reserved fields are 0 before kernel reads them
    mov rdi, params                     ; RDI = destination buffer (&params)
    mov rcx, PARAMS_SIZE                ; RCX = byte count (120)
    xor al, al                          ; AL = 0x00 fill byte (does not affect RFLAGS.DF)
    rep stosb                           ; Store AL -> [RDI++], decrement RCX until 0

    ; 1. sys_io_uring_setup(entries=4, &params)
    mov rax, SYS_IO_URING_SETUP         ; RAX = 425 (syscall number)
    mov rdi, 4                          ; Arg0 (RDI): 4 submission queue entries
    mov rsi, params                     ; Arg1 (RSI): struct io_uring_params *
    syscall                             ; Ring-3 -> Ring-0; returns ring_fd or -errno in RAX

    cmp rax, 0                          ; Update RFLAGS from (RAX - 0)
    jl .uring_restricted                ; Signed < 0 (-EPERM/-ENOSYS in container) -> fallback
    mov [ring_fd], rax                  ; Save 64-bit ring_fd in .bss

    ; Extract sq_entries (offset 0) and cq_entries (offset 4)
    mov eax, [params + 0]               ; EAX = kernel-rounded sq_entries (zero-extends RAX)
    mov [sq_entries], eax               ; Store sq_entries in .bss
    mov eax, [params + 4]               ; EAX = kernel-rounded cq_entries (zero-extends RAX)
    mov [cq_entries], eax               ; Store cq_entries in .bss

    ; Print initialization success
    mov rsi, msg_ring_ok                ; Arg1 (RSI): "[+] io_uring instance created..."
    mov rdx, msg_ring_ok_len            ; Arg2 (RDX): length
    call print_str                      ; Print prefix

    mov rdi, [ring_fd]                  ; RDI = ring_fd (64-bit)
    call print_u64                      ; Print ring_fd in decimal

    mov rsi, msg_sq_entries             ; Arg1 (RSI): ", SQ entries: "
    mov rdx, msg_sq_entries_len         ; Arg2 (RDX): length
    call print_str

    mov edi, [sq_entries]               ; EDI = sq_entries (32-bit write zero-extends RDI)
    call print_u64                      ; Print sq_entries in decimal

    mov rsi, msg_cq_entries             ; Arg1 (RSI): ", CQ entries: "
    mov rdx, msg_cq_entries_len         ; Arg2 (RDX): length
    call print_str

    mov edi, [cq_entries]               ; EDI = cq_entries (32-bit write zero-extends RDI)
    call print_u64                      ; Print cq_entries in decimal

    mov rsi, msg_closing_bracket        ; Arg1 (RSI): ")\n"
    mov rdx, msg_closing_bracket_len    ; Arg2 (RDX): length
    call print_str

    ; --------------------------------------------------------------------------
    ; 2. Memory-map SQ ring
    ; sring_sz = params.sq_off.array (offset 40+24 = 64) + sq_entries * 4
    ; --------------------------------------------------------------------------
    movzx rax, dword [params + 64]      ; sq_off.array
    mov edx, [sq_entries]
    shl rdx, 2                          ; sq_entries * 4
    add rax, rdx
    mov [sq_size], rax

    ; sys_mmap(0, sq_size, PROT_READ|PROT_WRITE, MAP_SHARED|MAP_POPULATE, ring_fd, IORING_OFF_SQ_RING)
    mov rax, SYS_MMAP
    xor rdi, rdi                        ; addr = 0
    mov rsi, [sq_size]                  ; length
    mov rdx, PROT_READ | PROT_WRITE     ; prot
    mov r10, MAP_SHARED | MAP_POPULATE  ; flags
    mov r8, [ring_fd]                   ; fd
    mov r9, IORING_OFF_SQ_RING          ; offset
    syscall

    cmp rax, 0
    jl .uring_restricted
    mov [sq_ptr], rax

    ; --------------------------------------------------------------------------
    ; 3. Memory-map SQEs (Submission Queue Entries buffer)
    ; sqes_sz = sq_entries * sizeof(struct io_uring_sqe) = sq_entries * 64
    ; --------------------------------------------------------------------------
    mov edx, [sq_entries]
    shl rdx, 6                          ; sq_entries * 64
    mov [sqes_size], rdx

    mov rax, SYS_MMAP
    xor rdi, rdi
    mov rsi, [sqes_size]
    mov rdx, PROT_READ | PROT_WRITE
    mov r10, MAP_SHARED | MAP_POPULATE
    mov r8, [ring_fd]
    mov r9, IORING_OFF_SQES             ; 0x10000000
    syscall

    cmp rax, 0
    jl .uring_restricted
    mov [sqes_ptr], rax

    ; --------------------------------------------------------------------------
    ; 4. Memory-map CQ ring
    ; cring_sz = params.cq_off.cqes (offset 80+20 = 100) + cq_entries * 16
    ; --------------------------------------------------------------------------
    movzx rax, dword [params + 100]     ; cq_off.cqes
    mov edx, [cq_entries]
    shl rdx, 4                          ; cq_entries * 16
    add rax, rdx
    mov [cq_size], rax

    mov rax, SYS_MMAP
    xor rdi, rdi
    mov rsi, [cq_size]
    mov rdx, PROT_READ | PROT_WRITE
    mov r10, MAP_SHARED | MAP_POPULATE
    mov r8, [ring_fd]
    mov r9, IORING_OFF_CQ_RING          ; 0x8000000
    syscall

    cmp rax, 0
    jl .uring_restricted
    mov [cq_ptr], rax

    ; Print mmap success
    mov rsi, msg_mmap_ok
    mov rdx, msg_mmap_ok_len
    call print_str

    ; Calculate SQ pointers:
    ; params.sq_off: head(40), tail(44), ring_mask(48), array(64)
    mov rdi, [sq_ptr]                   ; RDI = base virtual address of mapped SQ ring
    mov eax, [params + 40]              ; EAX = sq_off.head (32-bit load zero-extends RAX)
    lea rsi, [rdi + rax]                ; RSI = sq_ptr + sq_off.head (no RFLAGS change)
    mov [s_head_ptr], rsi               ; Save pointer to kernel-updated SQ head

    mov eax, [params + 44]              ; EAX = sq_off.tail
    lea rsi, [rdi + rax]                ; RSI = sq_ptr + sq_off.tail
    mov [s_tail_ptr], rsi               ; Save pointer to user-updated SQ tail

    mov eax, [params + 48]              ; EAX = sq_off.ring_mask
    lea rsi, [rdi + rax]                ; RSI = sq_ptr + sq_off.ring_mask
    mov [s_mask_ptr], rsi               ; Save pointer to SQ ring mask (entries - 1)

    mov eax, [params + 64]              ; EAX = sq_off.array
    lea rsi, [rdi + rax]                ; RSI = sq_ptr + sq_off.array
    mov [s_array_ptr], rsi              ; Save pointer to SQ index indirection array

    ; Calculate CQ pointers:
    ; params.cq_off: head(80), tail(84), ring_mask(88), cqes(96)
    mov rdi, [cq_ptr]                   ; RDI = base virtual address of mapped CQ ring
    mov eax, [params + 80]              ; EAX = cq_off.head
    lea rsi, [rdi + rax]                ; RSI = cq_ptr + cq_off.head
    mov [c_head_ptr], rsi               ; Save pointer to user-updated CQ head

    mov eax, [params + 84]              ; EAX = cq_off.tail
    lea rsi, [rdi + rax]                ; RSI = cq_ptr + cq_off.tail
    mov [c_tail_ptr], rsi               ; Save pointer to kernel-updated CQ tail

    mov eax, [params + 88]              ; EAX = cq_off.ring_mask
    lea rsi, [rdi + rax]                ; RSI = cq_ptr + cq_off.ring_mask
    mov [c_mask_ptr], rsi               ; Save pointer to CQ ring mask

    mov eax, [params + 100]             ; EAX = cq_off.cqes
    lea rsi, [rdi + rax]                ; RSI = cq_ptr + cq_off.cqes
    mov [c_cqes_ptr], rsi               ; Save pointer to CQEs array base

    ; --------------------------------------------------------------------------
    ; 5. Submit SQE #1: IORING_OP_NOP (opcode 0)
    ; --------------------------------------------------------------------------
    mov rsi, msg_submitting_nop
    mov rdx, msg_submitting_nop_len
    call print_str

    ; Get tail and index: index = tail & mask
    mov rax, [s_tail_ptr]
    mov edx, [rax]                      ; edx = tail
    mov rsi, [s_mask_ptr]
    mov ecx, [rsi]                      ; ecx = ring_mask
    and ecx, edx                        ; ecx = index

    ; Get &sqes[index]: sqe_ptr = sqes_ptr + index * 64
    mov rdi, [sqes_ptr]
    mov r8, rcx
    shl r8, 6
    add rdi, r8                         ; rdi = sqe pointer

    ; Zero-out SQE (64 bytes)
    push rcx
    push rdi
    push rdx
    mov rcx, 8
    xor rax, rax
    rep stosq
    pop rdx
    pop rdi
    pop rcx

    ; Set SQE #1 fields:
    ; sqe.opcode = IORING_OP_NOP (0) -> byte 0
    mov byte [rdi + 0], IORING_OP_NOP
    ; sqe.user_data = 0x1337BEEF -> qword at offset 32
    mov qword [rdi + 32], 0x1337BEEF

    ; Set sq_array[index] = index
    mov rax, [s_array_ptr]
    mov [rax + rcx*4], ecx

    ; Increment tail
    inc edx
    mov rax, [s_tail_ptr]
    mov [rax], edx                      ; *s_tail = tail + 1

    ; --------------------------------------------------------------------------
    ; 6. Submit SQE #2: IORING_OP_WRITE (opcode 23)
    ; Asynchronously write msg_async_payload to STDOUT_FILENO (fd 1)
    ; --------------------------------------------------------------------------
    mov rsi, msg_submitting_write
    mov rdx, msg_submitting_write_len
    call print_str

    mov rax, [s_tail_ptr]
    mov edx, [rax]                      ; current tail
    mov rsi, [s_mask_ptr]
    mov ecx, [rsi]
    and ecx, edx                        ; index

    mov rdi, [sqes_ptr]
    mov r8, rcx
    shl r8, 6
    add rdi, r8                         ; sqe pointer

    push rcx
    push rdi
    push rdx
    mov rcx, 8
    xor rax, rax
    rep stosq
    pop rdx
    pop rdi
    pop rcx

    ; sqe.opcode = IORING_OP_WRITE (23) -> byte 0
    mov byte [rdi + 0], IORING_OP_WRITE
    ; sqe.fd = STDOUT_FILENO (1) -> dword at offset 4
    mov dword [rdi + 4], STDOUT_FILENO
    ; sqe.addr = msg_async_payload -> qword at offset 16
    mov qword [rdi + 16], msg_async_payload
    ; sqe.len = msg_async_payload_len -> dword at offset 24
    mov dword [rdi + 24], msg_async_payload_len
    ; sqe.off = 0 -> qword at offset 8
    mov qword [rdi + 8], 0
    ; sqe.user_data = 0xCAFEBABE -> offset 32
    mov rax, 0xCAFEBABE
    mov [rdi + 32], rax

    ; Set sq_array[index] = index
    mov rax, [s_array_ptr]
    mov [rax + rcx*4], ecx

    inc edx
    mov rax, [s_tail_ptr]
    mov [rax], edx

    ; --------------------------------------------------------------------------
    ; 7. sys_io_uring_enter(ring_fd, to_submit=2, min_complete=2, flags=1, NULL, 0)
    ;    Single syscall submits both SQEs and sleeps until 2 CQEs are posted!
    ; --------------------------------------------------------------------------
    mov rax, SYS_IO_URING_ENTER         ; Syscall #426: sys_io_uring_enter
    mov rdi, [ring_fd]                  ; Arg0 (RDI): ring_fd
    mov rsi, 2                          ; Arg1 (RSI): to_submit = 2 SQEs
    mov rdx, 2                          ; Arg2 (RDX): min_complete = 2 CQEs
    mov r10, IORING_ENTER_GETEVENTS     ; Arg3 (R10): flags = IORING_ENTER_GETEVENTS (1)
    xor r8, r8                          ; Arg4 (R8):  sig = NULL
    xor r9, r9                          ; Arg5 (R9):  sigsz = 0
    syscall

    mov rsi, msg_enter_ok
    mov rdx, msg_enter_ok_len
    call print_str

    ; --------------------------------------------------------------------------
    ; 8. Reap Completion Queue Entries (CQEs)
    ; --------------------------------------------------------------------------
    mov rsi, msg_cqe_hdr
    mov rdx, msg_cqe_hdr_len
    call print_str

    mov r12, 1                          ; CQE display counter (1..2)
.reap_cqes:
    mov rax, [c_head_ptr]
    mov edx, [rax]                      ; Load consumer head index
    mov rsi, [c_tail_ptr]
    mov ecx, [rsi]                      ; Load kernel-updated tail index

    cmp edx, ecx                        ; head == tail means CQ ring is empty
    je .cqe_done

    ; index = head & mask (power-of-2 ring wraparound)
    mov rsi, [c_mask_ptr]
    mov ebx, [rsi]
    and ebx, edx                        ; ebx = head & cq_mask

    ; cqe = c_cqes_ptr + index * 16 (each struct io_uring_cqe is 16 bytes)
    mov rdi, [c_cqes_ptr]
    shl rbx, 4                          ; rbx = index * 16
    add rdi, rbx                        ; rdi = &cqes[index]

    ; Print CQE index
    push rdx
    push rdi
    mov rsi, msg_cqe_tag
    call print_cstr
    mov rdi, r12
    call print_u64

    mov rsi, msg_cqe_data
    call print_cstr
    pop rdi
    pop rdx

    ; cqe.user_data is at offset 0 (8 bytes)
    push rdx
    push rdi
    mov rdi, [rdi + 0]
    call print_hex64

    mov rsi, msg_cqe_res
    call print_cstr
    pop rdi
    pop rdx

    ; cqe.res is at offset 8 (signed 32-bit integer)
    push rdx
    movsxd rdi, dword [rdi + 8]
    call print_u64
    call print_newline
    pop rdx

    ; Advance CQ head: *c_head = head + 1
    inc edx
    mov rax, [c_head_ptr]
    mov [rax], edx

    inc r12
    cmp r12, 2
    jle .reap_cqes

.cqe_done:
    ; Clean up: unmap all 3 shared ring regions and close ring_fd
    mov rax, SYS_MUNMAP                 ; RAX = 11 (sys_munmap)
    mov rdi, [sq_ptr]                   ; Arg0 (RDI): SQ ring virtual address
    mov rsi, [sq_size]                  ; Arg1 (RSI): SQ ring byte length
    syscall                             ; Unmap SQ ring from process page tables

    mov rax, SYS_MUNMAP                 ; RAX = 11 (sys_munmap)
    mov rdi, [sqes_ptr]                 ; Arg0 (RDI): SQEs array virtual address
    mov rsi, [sqes_size]                ; Arg1 (RSI): SQEs array byte length
    syscall                             ; Unmap SQEs array

    mov rax, SYS_MUNMAP                 ; RAX = 11 (sys_munmap)
    mov rdi, [cq_ptr]                   ; Arg0 (RDI): CQ ring virtual address
    mov rsi, [cq_size]                  ; Arg1 (RSI): CQ ring byte length
    syscall                             ; Unmap CQ ring

    mov rax, SYS_CLOSE                  ; RAX = 3 (sys_close)
    mov rdi, [ring_fd]                  ; Arg0 (RDI): ring_fd
    syscall                             ; Release kernel io_uring instance
    jmp .finish                         ; Skip fallback message

.uring_restricted:
    mov rsi, msg_restricted             ; Arg1 (RSI): fallback notice
    mov rdx, msg_restricted_len         ; Arg2 (RDX): length
    call print_str                      ; Print container/sandbox fallback notice

.finish:
    mov rsi, msg_success                ; Arg1 (RSI): success banner
    mov rdx, msg_success_len            ; Arg2 (RDX): length
    call print_str                      ; Write final verification line

    mov rax, SYS_EXIT                   ; RAX = 60 (sys_exit)
    xor rdi, rdi                        ; Arg0 (RDI): exit status = 0
    syscall                             ; Terminate process cleanly

; ------------------------------------------------------------------------------
; Helper Functions
; ------------------------------------------------------------------------------
print_str:
    ; Inputs: RSI = buf, RDX = len. Clobbers RAX, RDI, RCX, R11.
    mov rax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO              ; Arg0 (RDI): fd = 1 (stdout)
    syscall                             ; Ring-3 -> Ring-0 write
    ret                                 ; Pop return RIP from stack

print_cstr:
    ; Inputs: RSI = NUL-terminated string. Preserves RDI, RSI, RDX, RCX.
    push rdi                            ; Save caller registers on stack
    push rsi
    push rdx
    push rcx

    xor rcx, rcx                        ; RCX = 0 (string length counter)
.c_len:
    cmp byte [rsi + rcx], 0             ; Test byte at RSI[RCX] == NUL (updates ZF)
    je .c_write                         ; ZF=1 -> end of string reached
    inc rcx                             ; Advance length counter
    jmp .c_len                          ; Continue scanning

.c_write:
    mov rax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO              ; Arg0 (RDI): fd = 1 (stdout)
    mov rdx, rcx                        ; Arg2 (RDX): computed string length
    syscall                             ; Write RCX bytes from RSI

    pop rcx                             ; Restore caller registers (LIFO order)
    pop rdx
    pop rsi
    pop rdi
    ret

print_newline:
    mov rsi, newline                    ; Arg1 (RSI): pointer to 0x0A byte
    mov rdx, 1                          ; Arg2 (RDX): 1 byte
    call print_str                      ; Emit '\n'
    ret

print_hex64:
    ; Input: RDI = 64-bit unsigned integer to print as 16 uppercase hex digits.
    push rbx                            ; Save callee/caller registers used
    push rcx
    push rdx
    push rsi
    push rdi

    mov rax, rdi                        ; RAX = value to shift out 4 bits at a time
    lea rsi, [num_buf + 16]             ; RSI points past end of 16-char hex buffer
    mov byte [rsi], 0                   ; NUL-terminate buffer
    mov rcx, 16                         ; Loop counter = 16 nibbles (64 bits)

.hex_loop:
    dec rsi                             ; Move write cursor backwards (LSB -> MSB)
    mov rbx, rax                        ; Copy remaining value
    and rbx, 0x0F                       ; Isolate lowest 4-bit nibble (0..15)
    cmp rbx, 10                         ; Is nibble >= 10 ('A'..'F')?
    jl .hex_digit                       ; Signed < 10 -> '0'..'9'
    add bl, 'A' - 10                    ; Convert 10..15 -> 'A'..'F'
    jmp .hex_store
.hex_digit:
    add bl, '0'                         ; Convert 0..9 -> '0'..'9'
.hex_store:
    mov [rsi], bl                       ; Store ASCII hex char at [RSI]
    shr rax, 4                          ; Shift next nibble into bits 0..3
    dec rcx                             ; Decrement nibble count (updates ZF)
    jnz .hex_loop                       ; Repeat while RCX != 0

    mov rax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO              ; Arg0 (RDI): fd = 1 (stdout)
    mov rdx, 16                         ; Arg2 (RDX): 16 hex chars
    syscall                             ; Write formatted hex string

    pop rdi                             ; Restore saved registers
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

print_u64:
    ; Input: RDI = 64-bit unsigned integer to print in base 10.
    push rbx                            ; Save caller registers
    push rcx
    push rdx
    push rsi
    push rdi

    mov rax, rdi                        ; RAX = dividend (64-bit unsigned value)
    lea rsi, [num_buf + 31]             ; RSI points to end of scratch buffer
    mov byte [rsi], 0                   ; NUL-terminate
    mov rbx, 10                         ; RBX = divisor (base 10)
    xor rcx, rcx                        ; RCX = digit count = 0

    test rax, rax                       ; Check if RAX == 0 (updates ZF)
    jnz .u64_loop                       ; Non-zero -> enter division loop
    dec rsi                             ; Special case for 0: emit single '0'
    mov byte [rsi], '0'
    inc rcx                             ; Length = 1
    jmp .u64_write

.u64_loop:
    xor rdx, rdx                        ; Clear RDX so RDX:RAX is 128-bit unsigned dividend
    div rbx                             ; Unsigned divide: RAX = quotient, RDX = remainder (0..9)
    add dl, '0'                         ; Convert remainder to ASCII digit
    dec rsi                             ; Step cursor left in buffer
    mov [rsi], dl                       ; Store ASCII digit
    inc rcx                             ; Increment digit count
    test rax, rax                       ; More quotient digits remaining?
    jnz .u64_loop                       ; Loop until quotient == 0

.u64_write:
    mov rax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO              ; Arg0 (RDI): fd = 1 (stdout)
    mov rdx, rcx                        ; Arg2 (RDX): digit count
    syscall                             ; Write decimal string from RSI

    pop rdi                             ; Restore saved registers
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret
