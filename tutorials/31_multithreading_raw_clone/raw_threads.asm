; ==============================================================================
; tutorials/31_multithreading_raw_clone/raw_threads.asm
; Native Linux Multithreading using raw sys_clone (Syscall 56) without libc / pthreads.
;
; Concepts:
; - Linux clone flags: CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD
; - User-space stack allocation with sys_mmap (Syscall 9)
; - Top-of-stack alignment (x86-64 stack grows downward)
; - Passing arguments/work to the child thread via shared memory
; - Atomic coordination (spin-wait / atomic exchange) between threads

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #define _GNU_SOURCE
; #include <sched.h>
; #include <sys/mman.h>
; #include <unistd.h>
; #include <stdint.h>
; #include <immintrin.h> // _mm_pause
;
; #define STACK_SIZE 16384
; static volatile uint64_t shared_counter = 0;
; static volatile uint64_t thread_finished = 0;
;
; static int worker_thread(void *arg) {
;     // Equivalent to .worker_thread_entry:
;     write(1, "[Worker Thread] Hello from the raw kernel thread! Computing sum...\n", 67);
;     for (int i = 0; i < 10000; i++) {
;         // Atomic increment across shared memory space
;         __atomic_fetch_add(&shared_counter, 1, __ATOMIC_SEQ_CST); // lock inc
;     }
;     write(1, "[Worker Thread] Computation complete. Exiting thread.\n", 53);
;     thread_finished = 1;
;     _exit(0); // Under CLONE_THREAD, sys_exit(60) terminates only this thread
; }
;
; int main(void) {
;     write(1, "[Main Thread] Process started. Spawning worker thread via sys_clone...\n", 71);
;
;     // 1. Allocate dedicated thread stack via anonymous mmap
;     void *stack = mmap(NULL, STACK_SIZE, PROT_READ | PROT_WRITE,
;                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
;     void *stack_top = (char *)stack + STACK_SIZE - 16; // 16-byte ABI stack alignment
;
;     // 2. Spawn thread sharing memory and file descriptors
;     int flags = CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD;
;     clone(worker_thread, stack_top, flags, NULL);
;
;     // 3. Main thread spin-waits on completion flag
;     while (!thread_finished) {
;         _mm_pause(); // Low-latency CPU pipeline pause
;     }
;     // Format and print shared_counter
;     _exit(0);
; }
; ==============================================================================
;
; CPU & MULTITHREADED MEMORY EXECUTION VISUALIZATION (sys_clone + Shared CR3):
;
;   1. Child Stack Allocation (sys_mmap):
;      [base] +-----------------------------------+ [base + 16384]
;             |  16 KiB Anonymous RW Page(s)      | <-- RSP_child = base + 16384 - 16
;             +-----------------------------------+     (grows downward, 16B aligned)
;
;   2. sys_clone(CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD):
;      Both threads share the SAME CR3 page table (same .data / .bss / heap)!
;
;      CPU Core A (Main Thread, RAX = child TID)   CPU Core B (Worker Thread, RAX = 0)
;      +---------------------------------------+   +---------------------------------+
;      | .main_thread_wait:                    |   | .worker_thread_entry:           |
;      |   pause  <-- yields pipeline/SMT slot |   |   loop 10,000x:                 |
;      |   mov rax, [thread_finished]          |   |     lock inc [shared_counter]   |
;      |   test rax, rax  (still 0 -> loop)    |   |     (MESI M-state cache lock)   |
;      +---------------------------------------+   +---------------------------------+
;                          ^                                       |
;                          |   Cache Coherency (MESI) propagates   |
;                          +--- [thread_finished] = 1 <------------+
;      | Wakes up -> reads shared_counter      |   | sys_exit(60) exits ONLY worker  |
;      | Formats 64-bit value as 16 hex chars  |   | (CLONE_THREAD keeps main alive) |
;      | Prints "0x0000000000002710 [OK]"      |   +---------------------------------+
;      +---------------------------------------+
; ==============================================================================

global _start

%define SYS_WRITE   1                   ; Linux x86-64 syscall #1
%define SYS_MMAP    9                   ; Linux x86-64 syscall #9
%define SYS_CLONE   56                  ; Linux x86-64 syscall #56
%define SYS_EXIT    60                  ; Linux x86-64 syscall #60

%define STDOUT_FILENO 1                 ; Standard output file descriptor

; Memory protection and flags for mmap
%define PROT_READ   0x1                 ; Page readable
%define PROT_WRITE  0x2                 ; Page writable
%define MAP_PRIVATE 0x02                ; Private copy-on-write mapping
%define MAP_ANON    0x20                ; Not backed by any file (zero-initialized)

; Linux clone() flags:
; 0x00000100 : CLONE_VM      (Share virtual memory / CR3 page tables)
; 0x00000200 : CLONE_FS      (Share file system info: cwd, umask)
; 0x00000400 : CLONE_FILES   (Share file descriptor table)
; 0x00000800 : CLONE_SIGHAND (Share signal handlers)
; 0x00010000 : CLONE_THREAD  (Same thread group ID / TGID)
%define CLONE_FLAGS (0x00000100 | 0x00000200 | 0x00000400 | 0x00000800 | 0x00010000)

%define STACK_SIZE  16384     ; 16 KB thread stack (4 x 4 KiB pages)

section .data
    msg_main_start  db "[Main Thread] Process started. Spawning worker thread via sys_clone...", 10
    len_main_start  equ $ - msg_main_start

    msg_worker_run  db "[Worker Thread] Hello from the raw kernel thread! Computing sum...", 10
    len_worker_run  equ $ - msg_worker_run

    msg_worker_done db "[Worker Thread] Computation complete. Exiting thread.", 10
    len_worker_done equ $ - msg_worker_done

    msg_main_done   db "[Main Thread] Worker finished! Shared counter value = 0x"
    len_main_done   equ $ - msg_main_done

    msg_success     db " [OK]", 10
    len_success     equ $ - msg_success

    newline         db 10

    ; Shared variables between main thread and worker thread (8-byte aligned for atomic R/W)
    align 8
    shared_counter  dq 0                ; Incremented atomically 10,000 times by worker
    thread_finished dq 0                ; Synchronization flag set to 1 by worker when done

section .bss
    hex_buffer      resb 16             ; 16 ASCII hex digits for 64-bit shared_counter

section .text

_start:
    ; 1. Print start message from main thread
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): fd = 1
    lea     rsi, [rel msg_main_start]   ; Arg1 (RSI): RIP-relative address of banner
    mov     rdx, len_main_start         ; Arg2 (RDX): byte length
    syscall

    ; 2. Allocate separate stack for the child thread using sys_mmap
    ; mmap(NULL, STACK_SIZE, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    mov     rax, SYS_MMAP               ; Syscall #9: sys_mmap
    xor     rdi, rdi                    ; Arg0 (RDI): addr = NULL (kernel chooses virtual addr)
    mov     rsi, STACK_SIZE             ; Arg1 (RSI): length = 16KB
    mov     rdx, PROT_READ | PROT_WRITE ; Arg2 (RDX): RW permissions (no EXEC needed for stack)
    mov     r10, MAP_PRIVATE | MAP_ANON ; Arg3 (R10): private anonymous zeroed pages
    mov     r8, -1                      ; Arg4 (R8):  fd = -1 (required for MAP_ANONYMOUS)
    xor     r9, r9                      ; Arg5 (R9):  offset = 0
    syscall                             ; Returns base VA of new mapping in RAX (or -errno)

    test    rax, rax                    ; Macro-op fuses with js: sets SF = sign bit of RAX
    js      .error_exit                 ; If RAX < 0 (MSB=1), mmap failed

    ; Calculate top of child stack:
    ; The stack grows DOWNWARDS from high memory to low memory.
    ; Top of stack = allocated_base + STACK_SIZE
    ; Subtract 16 to keep 16-byte alignment per System V AMD64 ABI.
    lea     rsi, [rax + STACK_SIZE - 16] ; RSI = child_stack top pointer for sys_clone

    ; 3. Call sys_clone (Syscall 56)
    ; In x86-64 Linux sys_clone:
    ; RAX = 56
    ; RDI = clone_flags
    ; RSI = child_stack top pointer
    ; RDX = ptid (parent TID ptr, NULL)
    ; R10 = ctid (child TID ptr, NULL)
    ; R8  = tls  (thread-local storage descriptor, NULL)
    mov     rax, SYS_CLONE              ; Syscall #56: sys_clone
    mov     rdi, CLONE_FLAGS            ; Arg0 (RDI): thread-sharing flags
    ; rsi is already set to the child stack top pointer (Arg1)
    xor     rdx, rdx                    ; Arg2 (RDX): ptid = NULL
    xor     r10, r10                    ; Arg3 (R10): ctid = NULL
    xor     r8, r8                      ; Arg4 (R8):  tls = NULL
    syscall                             ; Kernel clones task_struct; returns child TID to parent, 0 to child!

    test    rax, rax                    ; Inspect return value in each thread
    js      .error_exit                 ; Negative -> clone failed
    jz      .worker_thread_entry        ; RAX == 0 -> child thread jumps to worker entry with RSP = RSI

    ; --------------------------------------------------------------------------
    ; MAIN THREAD EXECUTION PATH (rax > 0 contains child TID)
    ; --------------------------------------------------------------------------
.main_thread_wait:
    ; Spin-wait on thread_finished flag.
    ; `pause` (F3 90) hints to the CPU that this is a spin-wait loop:
    ; reduces power, yields SMT execution units, and avoids memory-order pipeline flushes.
    pause
    mov     rax, [rel thread_finished]  ; Load shared flag (aligned 64-bit load is atomic on x86-64)
    test    rax, rax                    ; Check if 0 (macro-op fuses with jz)
    jz      .main_thread_wait           ; Keep spinning until worker writes 1

    ; Worker has finished! Output the computed shared counter
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_main_done]    ; Arg1 (RSI): prefix string
    mov     rdx, len_main_done          ; Arg2 (RDX): length
    syscall

    ; Format shared_counter into 16-char hex_buffer
    mov     rax, [rel shared_counter]   ; Load final counter value (expected 10000 = 0x2710)
    lea     rdi, [rel hex_buffer]       ; Arg0 (RDI): output buffer
    call    to_hex_str                  ; Convert RAX -> 16 ASCII hex chars

    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): stdout
    lea     rsi, [rel hex_buffer]       ; Arg1 (RSI): formatted hex digits
    mov     rdx, 16                     ; Arg2 (RDX): 16 chars
    syscall

    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_success]      ; Arg1 (RSI): " [OK]\n"
    mov     rdx, len_success            ; Arg2 (RDX): length
    syscall

    ; Clean exit for main process
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit
    xor     rdi, rdi                    ; Arg0 (RDI): exit code 0
    syscall

    ; --------------------------------------------------------------------------
    ; WORKER THREAD ENTRY POINT (Executes concurrently on Core B with child RSP)
    ; --------------------------------------------------------------------------
.worker_thread_entry:
    ; We are now executing in the child thread using our custom mmap-allocated stack!
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): stdout (shared FD table via CLONE_FILES)
    lea     rsi, [rel msg_worker_run]   ; Arg1 (RSI): worker start banner
    mov     rdx, len_worker_run         ; Arg2 (RDX): length
    syscall

    ; Perform concurrent work: increment shared_counter 10000 times atomically
    mov     rcx, 10000                  ; Loop counter = 10,000 iterations
.compute_loop:
    lock inc qword [rel shared_counter] ; LOCK prefix asserts cache-line ownership (MESI M-state) + full fence
    loop    .compute_loop               ; Decrements RCX and branches if RCX != 0

    ; Print worker completed message
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT_FILENO          ; Arg0 (RDI): stdout
    lea     rsi, [rel msg_worker_done]  ; Arg1 (RSI): completion banner
    mov     rdx, len_worker_done        ; Arg2 (RDX): length
    syscall

    ; Set completion flag atomically so main thread wakes up
    ; x86-64 TSO guarantees earlier `lock inc` stores are globally visible before this store.
    mov     qword [rel thread_finished], 1 ; Store 1 (aligned 64-bit write is atomic on x86-64)

    ; Exit worker thread
    ; Note: With CLONE_THREAD, sys_exit (60) terminates only the calling thread,
    ; while sys_exit_group (231) would terminate all threads in the process!
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit (this thread only)
    xor     rdi, rdi                    ; Arg0 (RDI): status = 0
    syscall

.error_exit:
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit
    mov     rdi, 1                      ; Arg0 (RDI): status = 1 (error)
    syscall

; ------------------------------------------------------------------------------
; Helper: Convert 64-bit value in RAX to 16 hex characters in buffer RDI
; Inputs:  RAX = 64-bit unsigned integer, RDI = 16-byte destination buffer
; Clobbers: RAX (rotated back to original), RCX, RDX, RDI
; ------------------------------------------------------------------------------
to_hex_str:
    mov     rcx, 16                     ; 16 nibbles (16 * 4 = 64 bits)
.hex_loop:
    rol     rax, 4                      ; Rotate top nibble [63:60] into bottom nibble [3:0]
    mov     dl, al                      ; Copy low byte into DL
    and     dl, 0x0F                    ; Isolate low 4-bit nibble (0..15)
    cmp     dl, 10                      ; Is nibble >= 10 (A..F) or < 10 (0..9)?
    jl      .is_digit                   ; < 10 -> ASCII '0'..'9'
    add     dl, 'A' - 10                ; 10..15 -> ASCII 'A'..'F'
    jmp     .store_char
.is_digit:
    add     dl, '0'                     ; 0..9 -> ASCII '0'..'9'
.store_char:
    mov     [rdi], dl                   ; Write ASCII character to hex_buffer[i]
    inc     rdi                         ; Advance buffer pointer
    dec     rcx                         ; Decrement nibble counter (macro-op fuses with jnz)
    jnz     .hex_loop                   ; Repeat for all 16 nibbles
    ret
