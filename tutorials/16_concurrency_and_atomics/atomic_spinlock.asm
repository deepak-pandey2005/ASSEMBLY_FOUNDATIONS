; ==============================================================================
; Program: atomic_spinlock.asm
; Description: Implements a hardware spinlock using LOCK CMPXCHG and atomic XADD
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <stdbool.h>
; #include <unistd.h>
; #include <immintrin.h> // for _mm_pause()
;
; static uint32_t lock_var = 0; // 0 = Unlocked, 1 = Locked
; static uint32_t shared_counter = 0;
;
; void spinlock_lock(uint32_t *lock) {
;     // Atomic Compare-And-Swap (CAS)
;     while (!__sync_bool_compare_and_swap(lock, 0, 1)) {
;         _mm_pause(); // Intel PAUSE instruction optimizes spin-wait loops
;     }
; }
;
; void spinlock_unlock(uint32_t *lock) {
;     __atomic_store_n(lock, 0, __ATOMIC_RELEASE);
; }
;
; int main(void) {
;     // 1. Acquire spinlock
;     spinlock_lock(&lock_var);
;     write(STDOUT_FILENO, "[+] Spinlock acquired atomically via LOCK CMPXCHG!\n", 51);
;
;     // 2. Critical Section: Atomic fetch-and-add (__sync_fetch_and_add)
;     __sync_fetch_and_add(&shared_counter, 1);
;
;     // 3. Release spinlock
;     spinlock_unlock(&lock_var);
;     write(STDOUT_FILENO, "[+] Critical section executed. Spinlock released!\n", 50);
;
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (x86-64 Cache-Coherent Atomics & Spinlock Flow):
; ------------------------------------------------------------------------------
;   Core 0 (this thread)                         L1d Cache / MESI Bus
;   +-------------------------------+            +---------------------------+
;   | spinlock_lock(&lock_var):     |            | Cache line containing     |
;   |   EAX = 0 (expected)          |            | [lock_var] (64B aligned)  |
;   |   EDX = 1 (desired)           |            +---------------------------+
;   |   lock cmpxchg [rdi], edx ----+---RMW----->| Acquires Exclusive (E/M)  |
;   +-------------------------------+   Lock     | ownership, drains store   |
;          |                                     | buffer (full MFENCE!).    |
;          +-- if [rdi] == 0: [rdi]=1, ZF=1 ---->+---> .acquired -> ret      |
;          +-- if [rdi] != 0: EAX=[rdi], ZF=0    |                           |
;                   |                            |                           |
;                   v                            |                           |
;            +-------------+                     |                           |
;            |   PAUSE     | (delays ~40-140     | Avoids memory-order       |
;            |  jmp .spin  |  cycles; saves power| pipeline clear on exit)   |
;            +-------------+                     +---------------------------+
;
;   Critical Section & Release:
;   [lock xadd [shared_counter], 1] --> Atomic Read-Modify-Write (EAX=old val)
;   [mov dword [rdi], 0]            --> x86-TSO guarantees store-release order
;   [syscall RAX=1 / RAX=60]        --> Ring-3 -> Ring-0 kernel transition
; ==============================================================================

section .data
    msg_acquired: db "[+] Spinlock acquired atomically via LOCK CMPXCHG!", 10
    len_acquired: equ $ - msg_acquired

    msg_released: db "[+] Critical section executed. Spinlock released!", 10
    len_released: equ $ - msg_released

    lock_var: dd 0              ; 0 = Unlocked, 1 = Locked (32-bit atomic word)

section .bss
    shared_counter: resd 1      ; 32-bit shared counter in BSS (zero-initialized by ELF loader)

section .text
global _start

; ------------------------------------------------------------------------------
; Routine: spinlock_lock
; Input: RDI = pointer to 32-bit lock variable
; Clobbers: EAX, EDX, RFLAGS (CF, PF, AF, ZF, SF, OF)
; C equivalent:
;   while (!__sync_bool_compare_and_swap(lock, 0, 1)) { _mm_pause(); }
; ------------------------------------------------------------------------------
spinlock_lock:
.spin:
    xor eax, eax                ; EAX = 0 (expected unlocked value); also zeros upper 32 bits of RAX
    mov edx, 1                  ; EDX = 1 (desired locked value); zeros upper 32 bits of RDX
    lock cmpxchg [rdi], edx     ; Atomic RMW + full memory barrier:
                                ;   if ([rdi] == EAX) { [rdi] = EDX; ZF = 1; }
                                ;   else              { EAX = [rdi]; ZF = 0; }
    jz .acquired                ; Branch if ZF == 1 (macro-op / flag check: lock acquired!)

    pause                       ; Hint to CPU: spin-wait loop (reduces power, avoids SMT starvation
                                ; and prevents speculative memory-order violation pipeline flush)
    jmp .spin                   ; Retry CAS loop

.acquired:
    ret                         ; Pop 64-bit return address from [RSP] and return to caller

; ------------------------------------------------------------------------------
; Routine: spinlock_unlock
; Input: RDI = pointer to 32-bit lock variable
; C equivalent: *lock = 0;
; ------------------------------------------------------------------------------
spinlock_unlock:
    ; Simple store with release semantics (on x86 TSO, normal stores have release order:
    ; all prior loads/stores become globally visible before this store).
    mov dword [rdi], 0          ; Store 0 -> lock_var (releases spinlock)
    ret                         ; Return to caller

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; 1. Acquire spinlock
    ; C equivalent: spinlock_lock(&lock_var);
    lea rdi, [lock_var]         ; RDI = address of lock_var (Arg1 in System V / internal convention)
    call spinlock_lock          ; Push return RIP onto stack; jump to spinlock_lock

    ; Print acquired message via sys_write(1, msg_acquired, len_acquired)
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    mov rsi, msg_acquired       ; RSI = buffer pointer
    mov rdx, len_acquired       ; RDX = byte length
    syscall                     ; Ring-3 -> Ring-0 kernel transition (clobbers RCX, R11)

    ; 2. Critical Section: Atomic fetch-and-add (LOCK XADD)
    ;    LOCK prefix locks cache line; exchanges EAX with [shared_counter] and stores sum.
    ; C equivalent: __sync_fetch_and_add(&shared_counter, 1);
    mov eax, 1                  ; EAX = increment delta (1)
    lock xadd [shared_counter], eax ; Atomic: tmp = [shared_counter]; [shared_counter] += EAX; EAX = tmp

    ; 3. Release spinlock
    ; C equivalent: spinlock_unlock(&lock_var);
    lea rdi, [lock_var]         ; RDI = &lock_var
    call spinlock_unlock        ; Release lock (*rdi = 0)

    ; Print released message via sys_write(1, msg_released, len_released)
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    mov rsi, msg_released       ; RSI = buffer pointer
    mov rdx, len_released       ; RDX = byte length
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Exit cleanly via sys_exit(0)
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit status 0)
    syscall                     ; Terminate process (does not return)
