; ==============================================================================
; Program: signal_handler.asm
; Description: Registers a custom signal handler for SIGUSR1 via sys_rt_sigaction
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <signal.h>
; #include <unistd.h>
; #include <string.h>
;
; void sigusr1_handler(int sig) {
;     const char msg[] = "[+] Signal SIGUSR1 successfully intercepted and handled!\n";
;     write(STDOUT_FILENO, msg, sizeof(msg) - 1);
; }
;
; int main(void) {
;     // 1. Install signal handler for SIGUSR1 (signal 10)
;     struct sigaction sa;
;     memset(&sa, 0, sizeof(sa));
;     sa.sa_handler = sigusr1_handler;
;     sigaction(SIGUSR1, &sa, NULL);
;
;     write(STDOUT_FILENO, "[+] Installing custom signal handler for SIGUSR1 (10)...\n", 57);
;
;     // 2. Raise SIGUSR1 to self
;     kill(getpid(), SIGUSR1);
;
;     write(STDOUT_FILENO, "[+] Process resumed after signal handling. Exiting cleanly.\n", 59);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (Linux x86-64 Signal Delivery & rt_sigreturn Flow):
; ------------------------------------------------------------------------------
;   User Space (Ring 3)                            Linux Kernel (Ring 0)
;   +----------------------------------+           +---------------------------+
;   | _start:                          |           |                           |
;   |  1. sys_rt_sigaction(10, &act) --+-syscall-->| Stores handler + restorer |
;   |  2. sys_getpid() -> sys_kill(10) +-syscall-->| Marks SIGUSR1 pending     |
;   +----------------------------------+           | On return to Ring 3:      |
;          ^                                       |  - Saves RIP/RSP/RFLAGS/  |
;          |                                       |    GPRs into ucontext     |
;          |                                       |    frame on user stack    |
;          |                                       |  - Pushes &restore_tramp  |
;          |                                       |    as [RSP] return addr   |
;          |                                       |  - Sets RIP=sigusr1_handl |
;          |                                       +-------------+-------------+
;          |                                                     |
;   +------+---------------------------+                         |
;   | sigusr1_handler(RDI=10):         |<------------------------+
;   |  sys_write(1, msg_caught, len)   |
;   |  ret  ---> pops &restore_tramp   |
;   +------+---------------------------+
;          |
;          v
;   +----------------------------------+           +---------------------------+
;   | restore_trampoline:              |           | Restores saved GPRs,      |
;   |  mov rax, 15 (sys_rt_sigreturn)  |-syscall-->| RFLAGS, RSP, and RIP from |
;   |  syscall                         |           | ucontext -> resumes _start|
;   +----------------------------------+           +---------------------------+
; ==============================================================================

section .data
    msg_install: db "[+] Installing custom signal handler for SIGUSR1 (10)...", 10
    len_install: equ $ - msg_install

    msg_caught:  db "[+] Signal SIGUSR1 successfully intercepted and handled!", 10
    len_caught:  equ $ - msg_caught

    msg_done:    db "[+] Process resumed after signal handling. Exiting cleanly.", 10
    len_done:    equ $ - msg_done

    ; struct sigaction (32 bytes minimum representation on x86_64)
    ; offset 0:  sa_handler pointer
    ; offset 8:  sa_flags (SA_RESTORER = 0x04000000)
    ; offset 16: sa_restorer pointer (points to sys_rt_sigreturn)
    ; offset 24: sa_mask (8 bytes zero)
    align 8                             ; Align struct sigaction to 8-byte boundary
    act:
        dq sigusr1_handler              ; sa_handler: Ring-3 entry point on SIGUSR1
        dq 0x04000000                   ; sa_flags: SA_RESTORER (mandatory on x86-64!)
        dq restore_trampoline           ; sa_restorer: kernel pushes this as return RIP
        dq 0                            ; sa_mask: 64-bit signal mask (0 = block none extra)

section .text
global _start

; ------------------------------------------------------------------------------
; Signal Restorer Trampoline: sys_rt_sigreturn (Syscall 15)
; Mandatory on x86_64 Linux when using SA_RESTORER: kernel never executes 'ret'
; back to interrupted code directly; user-space trampoline must invoke sigreturn.
; C equivalent: void restore_rt(void) { syscall(SYS_rt_sigreturn); }
; ------------------------------------------------------------------------------
restore_trampoline:
    mov rax, 15                         ; RAX = 15 (sys_rt_sigreturn)
    syscall                             ; Ring-3 -> Ring-0: pops ucontext & resumes interrupted RIP

; ------------------------------------------------------------------------------
; Custom Signal Handler for SIGUSR1
; Arguments passed by kernel: RDI = signal number (10)
; C equivalent: void sigusr1_handler(int sig)
; ------------------------------------------------------------------------------
sigusr1_handler:
    ; Print message from inside signal handler (note: sys_write is async-signal-safe)
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO; overwrites signo in RDI)
    lea rsi, [msg_caught]               ; RSI = message pointer
    mov rdx, len_caught                 ; RDX = byte length
    syscall                             ; Ring-3 -> Ring-0 kernel transition
    ret                                 ; Pops restore_trampoline from [RSP] and jumps to it

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; 1. Print installation message
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_install]              ; RSI = message pointer
    mov rdx, len_install                ; RDX = byte length
    syscall                             ; Ring-3 -> Ring-0 kernel transition

    ; 2. Register Signal Handler: sys_rt_sigaction(sig=10, act=&act, oldact=0, sigsetsize=8)
    ;    Note: 4th syscall arg is passed in R10 (not RCX).
    ; C equivalent: sigaction(SIGUSR1, &act, NULL);
    mov rax, 13                         ; RAX = 13 (sys_rt_sigaction)
    mov rdi, 10                         ; RDI = 10 (SIGUSR1)
    lea rsi, [act]                      ; RSI = pointer to struct sigaction
    xor rdx, rdx                        ; RDX = NULL (oldact)
    mov r10, 8                          ; R10 = 8 (sizeof(sigset_t) = 8 bytes)
    syscall                             ; Ring-3 -> Ring-0: installs handler in task->sighand

    ; 3. Trigger Signal by sending SIGUSR1 to our own PID: sys_kill(pid, sig)
    ; C equivalent: kill(getpid(), SIGUSR1);
    mov rax, 39                         ; RAX = 39 (sys_getpid)
    syscall                             ; Returns current PID in RAX
    mov rdi, rax                        ; RDI = self PID (arg1 for sys_kill)
    mov rsi, 10                         ; RSI = 10 (SIGUSR1; arg2 for sys_kill)
    mov rax, 62                         ; RAX = 62 (sys_kill)
    syscall                             ; Ring-3 -> Ring-0: kernel delivers SIGUSR1 before returning!

    ; 4. Execution resumes here after sigusr1_handler -> restore_trampoline -> sigreturn!
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_done]                 ; RSI = completion message
    mov rdx, len_done                   ; RDX = byte length
    syscall                             ; Ring-3 -> Ring-0

    ; Exit cleanly
    mov rax, 60                         ; RAX = 60 (sys_exit)
    xor rdi, rdi                        ; RDI = 0
    syscall                             ; Terminate process
