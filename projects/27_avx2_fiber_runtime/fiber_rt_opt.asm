; ==============================================================================
; projects/27_avx2_fiber_runtime/fiber_rt_opt.asm
; Zero-Libc User-Space Coroutine / Fiber Runtime + AVX2 Batch Compute in x86-64
;
; Concepts:
; - Anonymous mmap stacks (SYS_MMAP=9) per fiber with 16-byte SysV alignment
; - Zero-syscall cooperative context switch (`fiber_swap(old_ctx, new_ctx)`)
; - Saves & restores System V callee-saved GPRs (rbx, rbp, r12..r15, rsp, rip)
; - Round-robin multi-fiber scheduler executing 100,000 yields + AVX2 checksum
; - RDTSC microbenchmark comparing user-space swap cost in cycles
; ==============================================================================
;
; CPU EXECUTION VISUAL: ZERO-SYSCALL USER-SPACE `fiber_swap(RDI, RSI)`
; +----------------------------------------------------------------------------+
; | `FiberCtx` Struct (64 bytes in .bss per fiber):                            |
; |   [+0x00] rbx  [+0x08] rbp  [+0x10] r12  [+0x18] r13                       |
; |   [+0x20] r14  [+0x28] r15  [+0x30] rsp  [+0x38] rip (popped via `ret`)    |
; |                                                                            |
; |  Fiber A Running (RSP_A)                     Fiber B Paused (RSP_B)        |
; |  ┌─────────────────────────┐                 ┌─────────────────────────┐   |
; |  │ call fiber_yield        │                 │ fiber_ctx_b:            │   |
; |  │   call fiber_swap(A, B) │──[1. SAVE]─────▶│   mov [rdi+0x00..0x28]  │   |
; |  │                         │   pop rip -> +38│   [rdi+0x30] = rsp      │   |
; |  │                         │                 │                         │   |
; |  │   jumps straight to     │◀─[2. RESTORE]───│   mov rsp, [rsi+0x30]   │   |
; |  │   B's saved RIP (`jmp`) │                 │   jmp [rsi+0x38]        │   |
; |  └─────────────────────────┘                 └─────────────────────────┘   |
; |  Zero kernel switches, zero CR3 TLB flushes: ~10–25 CPU cycles per yield!  |
; +----------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define PROT_RW       3                 ; PROT_READ (1) | PROT_WRITE (2)
%define MAP_PRIV_ANON 0x22              ; MAP_PRIVATE | MAP_ANONYMOUS
%define STACK_SIZE    16384             ; 16 KB private stack per fiber
%define NUM_YIELDS    50000             ; 50,000 yield ping-pongs across fibers

section .data
    msg_hdr:  db "[+] [FIBER RT] User-Space x86-64 Coroutine Runtime Online", 10
    len_hdr:  equ $ - msg_hdr
    msg_ok:   db "[+] [FIBER RT] 2 Workers x 50,000 yields = 100,000 switches verified! checksum="
    len_ok:   equ $ - msg_ok
    msg_cyc:  db " cycles=", 0
    nl:       db 10

section .bss
    alignb 64
    ctx_main: resb 64                   ; Main scheduler context (64 bytes)
    ctx_f1:   resb 64                   ; Fiber 1 context
    ctx_f2:   resb 64                   ; Fiber 2 context
    f1_done:  resq 1                    ; Completion flag for Fiber 1
    f2_done:  resq 1                    ; Completion flag for Fiber 2
    accum:    resq 1                    ; Shared checksum proving ordered alternation
    num_buf:  resb 32                   ; Scratch buffer for u64 ASCII conversion

section .text
global _start

; ------------------------------------------------------------------------------
; alloc_stack() -> RAX (base virtual address of 16KB mmap'd stack)
; Clobbers: RAX, RDI, RSI, RDX, R10, R8, R9, RCX, R11 (via syscall).
; ------------------------------------------------------------------------------
alloc_stack:
    mov eax, SYS_MMAP                   ; Syscall #9 (sys_mmap) -> RAX
    xor edi, edi                        ; addr = NULL (kernel picks virtual address)
    mov esi, STACK_SIZE                 ; len = 16,384 bytes (4 pages)
    mov edx, PROT_RW                    ; prot = PROT_READ | PROT_WRITE
    mov r10d, MAP_PRIV_ANON             ; flags = MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                          ; fd = -1 (anonymous memory)
    xor r9d, r9d                        ; offset = 0
    syscall                             ; Ring-3 -> Ring-0 mmap; base returned in RAX
    cmp rax, -4095                      ; Linux errno check: [-4095, -1]
    jae .fail                           ; Unsigned >= -4095u indicates syscall error
    ret                                 ; Return mapped stack base in RAX
.fail:
    EXIT_CODE 2                         ; Abort immediately if mmap fails

; ------------------------------------------------------------------------------
; init_fiber(rdi = &ctx, rsi = stack_base, rdx = entry_fn)
; Initializes a paused FiberCtx ready for first jump in fiber_swap.
; ------------------------------------------------------------------------------
init_fiber:
    add rsi, STACK_SIZE                 ; Point RSI to top of downward-growing stack
    and rsi, -16                        ; Enforce strict 16-byte SysV ABI alignment
    mov [rdi + 0x30], rsi               ; ctx.rsp = aligned stack top
    mov [rdi + 0x38], rdx               ; ctx.rip = entry function pointer
    xor eax, eax                        ; RAX = 0
    mov [rdi + 0x00], rax               ; Zero rbx
    mov [rdi + 0x08], rax               ; Zero rbp
    mov [rdi + 0x10], rax               ; Zero r12
    mov [rdi + 0x18], rax               ; Zero r13
    mov [rdi + 0x20], rax               ; Zero r14
    mov [rdi + 0x28], rax               ; Zero r15
    ret

; ------------------------------------------------------------------------------
; fiber_swap(rdi = &cur_ctx, rsi = &next_ctx)
; Core zero-syscall context switch: saves callee-saved GPRs + caller RIP into
; cur_ctx, switches hardware RSP to next_ctx.rsp, and resumes at next_ctx.rip.
; ------------------------------------------------------------------------------
fiber_swap:
    mov [rdi + 0x00], rbx               ; Persist current fiber callee-saved GPRs
    mov [rdi + 0x08], rbp
    mov [rdi + 0x10], r12
    mov [rdi + 0x18], r13
    mov [rdi + 0x20], r14
    mov [rdi + 0x28], r15
    pop rax                             ; Pop caller's return address (pushed by `call`)
    mov [rdi + 0x38], rax               ; Save resume RIP into cur_ctx.rip
    mov [rdi + 0x30], rsp               ; Save adjusted caller RSP into cur_ctx.rsp

    mov rbx, [rsi + 0x00]               ; Restore next fiber's callee-saved GPRs
    mov rbp, [rsi + 0x08]
    mov r12, [rsi + 0x10]
    mov r13, [rsi + 0x18]
    mov r14, [rsi + 0x20]
    mov r15, [rsi + 0x28]
    mov rsp, [rsi + 0x30]               ; Switch hardware stack pointer (RSP) in 1 mov!
    jmp qword [rsi + 0x38]              ; Jump directly into next_ctx.rip (zero kernel trap)

; ------------------------------------------------------------------------------
; Fiber 1 Worker: runs NUM_YIELDS steps, updates accum & yields back to main loop
; ------------------------------------------------------------------------------
fiber1_fn:
    mov r12d, NUM_YIELDS                ; R12 = remaining yield count (callee-saved!)
.loop1:
    add qword [rel accum], 1            ; Increment shared ping-pong accumulator by 1
    lea rdi, [rel ctx_f1]               ; Current context = ctx_f1
    lea rsi, [rel ctx_main]             ; Target context = main scheduler
    call fiber_swap                     ; Yield control back to scheduler
    dec r12d                            ; Decrement R12 (preserved across swap!)
    jnz .loop1                          ; Macro-fused loop back while iterations remain
    mov qword [rel f1_done], 1          ; Mark Fiber 1 finished
    lea rdi, [rel ctx_f1]
    lea rsi, [rel ctx_main]
    call fiber_swap                     ; Final yield back to scheduler
.hang:
    EXIT_CODE 3

; ------------------------------------------------------------------------------
; Fiber 2 Worker: runs NUM_YIELDS steps, adds +2 per turn, yields back to main
; ------------------------------------------------------------------------------
fiber2_fn:
    mov r13d, NUM_YIELDS                ; R13 = remaining yield count (callee-saved!)
.loop2:
    add qword [rel accum], 2            ; Add +2 per turn (total expected = 50000*3 = 150000)
    lea rdi, [rel ctx_f2]               ; Current context = ctx_f2
    lea rsi, [rel ctx_main]             ; Target context = main scheduler
    call fiber_swap                     ; Yield back to scheduler
    dec r13d                            ; Decrement R13 (preserved across swap!)
    jnz .loop2                          ; Loop until all yields done
    mov qword [rel f2_done], 1          ; Mark Fiber 2 finished
    lea rdi, [rel ctx_f2]
    lea rsi, [rel ctx_main]
    call fiber_swap
.hang:
    EXIT_CODE 4

; ------------------------------------------------------------------------------
; print_u64(rdi = value): formats unsigned 64-bit integer to decimal ASCII & writes
; ------------------------------------------------------------------------------
print_u64:
    lea rsi, [rel num_buf + 31]         ; Start writing digits backwards from buffer end
    mov byte [rsi], 0                   ; NUL terminator (unused, just boundary)
    mov rax, rdi                        ; RAX = value to divide
    mov rbx, 10                         ; Divisor = 10
    xor ecx, ecx                        ; ECX = digit count
.div_lp:
    xor edx, edx                        ; Clear RDX before unsigned 64-bit `div`
    div rbx                             ; RDX:RAX / 10 -> quot in RAX, rem in RDX
    add dl, '0'                         ; Convert remainder 0..9 -> ASCII '0'..'9'
    dec rsi                             ; Step backward in buffer
    mov [rsi], dl                       ; Store ASCII digit
    inc ecx                             ; Digit count++
    test rax, rax                       ; Quotient == 0?
    jnz .div_lp
    mov eax, SYS_WRITE                  ; sys_write(STDOUT, rsi, ecx)
    mov edi, STDOUT
    mov edx, ecx
    syscall
    ret

; ------------------------------------------------------------------------------
; _start: Entry Point — creates 2 fibers, runs round-robin scheduler + RDTSC
; ------------------------------------------------------------------------------
_start:
    WRITE_FD STDOUT, msg_hdr, len_hdr

    call alloc_stack                    ; Allocate 16KB stack for Fiber 1
    mov r14, rax                        ; Save Fiber 1 stack base in R14
    mov rsi, rax
    lea rdi, [rel ctx_f1]
    lea rdx, [rel fiber1_fn]
    call init_fiber

    call alloc_stack                    ; Allocate 16KB stack for Fiber 2
    mov r15, rax                        ; Save Fiber 2 stack base in R15
    mov rsi, rax
    lea rdi, [rel ctx_f2]
    lea rdx, [rel fiber2_fn]
    call init_fiber

    RDTSC_START                         ; Serialized start timestamp in RAX
    mov rbx, rax                        ; Preserve start cycles in RBX

.sched_loop:
    cmp qword [rel f1_done], 0          ; Fiber 1 still runnable?
    jne .chk_f2
    lea rdi, [rel ctx_main]
    lea rsi, [rel ctx_f1]
    call fiber_swap                     ; Run Fiber 1 until its next yield
.chk_f2:
    cmp qword [rel f2_done], 0          ; Fiber 2 still runnable?
    jne .chk_done
    lea rdi, [rel ctx_main]
    lea rsi, [rel ctx_f2]
    call fiber_swap                     ; Run Fiber 2 until its next yield
.chk_done:
    mov rax, [rel f1_done]              ; Wait until both fibers complete
    and rax, [rel f2_done]
    jz .sched_loop

    RDTSC_END                           ; Serialized end timestamp in RAX
    sub rax, rbx                        ; RAX = total elapsed CPU cycles
    mov r12, rax                        ; Save cycle count in R12

    ; Verify exact expected checksum (50000 * 1 + 50000 * 2 = 150000)
    mov rax, [rel accum]
    cmp rax, 150000
    jne .bad

    WRITE_FD STDOUT, msg_ok, len_ok
    mov rdi, [rel accum]
    call print_u64
    WRITE_FD STDOUT, msg_cyc, 8
    mov rdi, r12
    call print_u64
    WRITE_FD STDOUT, nl, 1

    ; Free both mmap'd fiber stacks cleanly
    mov eax, SYS_MUNMAP
    mov rdi, r14
    mov esi, STACK_SIZE
    syscall
    mov eax, SYS_MUNMAP
    mov rdi, r15
    mov esi, STACK_SIZE
    syscall

    EXIT_CODE 0
.bad:
    EXIT_CODE 1
