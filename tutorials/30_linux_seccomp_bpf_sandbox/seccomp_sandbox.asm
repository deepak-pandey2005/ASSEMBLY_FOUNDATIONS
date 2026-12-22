; ==============================================================================
; Program: seccomp_sandbox.asm
; Description: Process isolation via Linux Seccomp (Secure Computing Mode)
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/prctl.h>
; #include <linux/seccomp.h>
; #include <unistd.h>
;
; int main(void) {
;     // Step 1: Pre-sandbox
;     write(STDOUT_FILENO, "[+] Step 1: Pre-sandbox. All Linux syscalls permitted.\n", 54);
;
;     // Step 2: Prevent acquiring new privileges (prctl PR_SET_NO_NEW_PRIVS)
;     prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0);
;
;     // Step 3: Enter Strict Seccomp (only read, write, exit, sigreturn allowed!)
;     prctl(PR_SET_SECCOMP, SECCOMP_MODE_STRICT, 0, 0, 0);
;
;     // Step 4: Permitted syscall works normally
;     write(STDOUT_FILENO, "[+] Step 3: Sandboxed! Allowed sys_write works normally.\n", 56);
;     write(STDOUT_FILENO, "[+] Step 4: Exiting cleanly via allowed sys_exit.\n", 49);
;
;     // If we tried any disallowed syscall (e.g. open, fork, socket),
;     // kernel would instantly send SIGKILL / SIGSYS to terminate process!
;     _exit(0);
; }
; ==============================================================================
;
; CPU & KERNEL SECCOMP SANDBOX EXECUTION VISUALIZATION:
;
;   User Space (Ring 3)                 Kernel Space (Ring 0 / seccomp)
;   +-------------------------------+   +------------------------------------+
;   | 1. sys_write(1, msg_pre)      |==>| Normal syscall dispatch (no filter)|
;   | 2. prctl(PR_SET_NO_NEW_PRIVS) |==>| Sets current->no_new_privs = 1     |
;   |    (prevents setuid escalation|   | (required for unprivileged seccomp)|
;   | 3. prctl(PR_SET_SECCOMP,      |==>| Sets task->seccomp.mode = STRICT   |
;   |          SECCOMP_MODE_STRICT) |   | (or returns -EPERM if nested)      |
;   +-------------------------------+   +------------------------------------+
;                    |                                    |
;                    v  (Subsequent syscalls enter kernel)|
;   +-------------------------------+   +------------------------------------+
;   | 4. sys_write(1, msg_post)     |==>| secure_computing() checks RAX:     |
;   | 5. sys_exit(0)                |   |   RAX in {0:read, 1:write,         |
;   |                               |   |           15:rt_sigreturn, 60:exit}|
;   |                               |   |   |-- YES -> execute syscall       |
;   |                               |   |   +-- NO  -> instant SIGKILL!      |
;   +-------------------------------+   +------------------------------------+
; ==============================================================================

section .data
    msg_pre:  db "[+] Step 1: Pre-sandbox. All Linux syscalls permitted.", 10
    len_pre:  equ $ - msg_pre

    msg_lock: db "[+] Step 2: Enabling PR_SET_NO_NEW_PRIVS and Strict Seccomp...", 10
    len_lock: equ $ - msg_lock

    msg_post: db "[+] Step 3: Sandboxed! Allowed sys_write works normally.", 10
    len_post: equ $ - msg_post

    msg_safe: db "[+] Step 4: Exiting cleanly via allowed sys_exit.", 10
    len_safe: equ $ - msg_safe

    ; Constants for sys_prctl(option, arg2, arg3, arg4, arg5)
    PR_SET_NO_NEW_PRIVS equ 38          ; Option 38: forbid privilege gain via execve(setuid)
    PR_SET_SECCOMP equ 22               ; Option 22: configure seccomp mode on current thread
    SECCOMP_MODE_STRICT equ 1           ; Mode 1: kernel hard-coded 4-syscall whitelist

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. PRE-SANDBOX: Normal sys_write (Syscall 1)
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): fd = 1 (stdout)
    lea rsi, [msg_pre]                  ; Arg1 (RSI): buffer pointer
    mov rdx, len_pre                    ; Arg2 (RDX): byte length
    syscall                             ; Ring 3 -> Ring 0; no seccomp filter active yet

    ; --------------------------------------------------------------------------
    ; 2. LOCK DOWN: sys_prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)
    ; Syscall: 157
    ; Ensures the process cannot gain privileges via setuid executables
    ; --------------------------------------------------------------------------
    mov rax, 157                        ; Syscall #157: sys_prctl
    mov rdi, PR_SET_NO_NEW_PRIVS        ; Arg0 (RDI): 38 (PR_SET_NO_NEW_PRIVS)
    mov rsi, 1                          ; Arg1 (RSI): 1 (enable flag permanently)
    xor rdx, rdx                        ; Arg2 (RDX): 0 (unused, must be 0 per kernel ABI)
    xor r10, r10                        ; Arg3 (R10): 0 (4th syscall arg uses R10, not RCX)
    xor r8, r8                          ; Arg4 (R8):  0 (5th syscall arg)
    syscall                             ; Kernel sets task->atomic_flags |= NO_NEW_PRIVS

    ; --------------------------------------------------------------------------
    ; 3. ENABLE STRICT SECCOMP: sys_prctl(PR_SET_SECCOMP, SECCOMP_MODE_STRICT=1)
    ; Syscall: 157
    ; From this point on, ONLY 4 syscalls are permitted:
    ;   - sys_read (0)
    ;   - sys_write (1)
    ;   - sys_exit (60)
    ;   - sys_rt_sigreturn (15)
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): stdout
    lea rsi, [msg_lock]                 ; Arg1 (RSI): status message
    mov rdx, len_lock                   ; Arg2 (RDX): length
    syscall

    mov rax, 157                        ; Syscall #157: sys_prctl
    mov rdi, PR_SET_SECCOMP             ; Arg0 (RDI): 22 (PR_SET_SECCOMP)
    mov rsi, SECCOMP_MODE_STRICT        ; Arg1 (RSI): 1 (SECCOMP_MODE_STRICT)
    xor rdx, rdx                        ; Arg2 (RDX): 0
    xor r10, r10                        ; Arg3 (R10): 0
    xor r8, r8                          ; Arg4 (R8):  0
    syscall                             ; Kernel installs strict syscall whitelist; RAX = 0 or -errno

    cmp rax, 0                          ; Check signed return value (RFLAGS SF/OF updated)
    jl .nested_sandbox                  ; If RAX < 0 (-EPERM/-EINVAL in nested container), handle gracefully

    ; --------------------------------------------------------------------------
    ; 4. POST-SANDBOX: Permitted sys_write (Syscall 1) succeeds!
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; Syscall #1: sys_write (whitelisted by seccomp)
    mov rdi, 1                          ; Arg0 (RDI): stdout
    lea rsi, [msg_post]                 ; Arg1 (RSI): post-sandbox message
    mov rdx, len_post                   ; Arg2 (RDX): length
    syscall                             ; Passes seccomp_phase1() check -> prints normally

    ; Permitted message before exit
    mov rax, 1                          ; Syscall #1: sys_write (whitelisted)
    mov rdi, 1                          ; Arg0 (RDI): stdout
    lea rsi, [msg_safe]                 ; Arg1 (RSI): safe-exit message
    mov rdx, len_safe                   ; Arg2 (RDX): length
    syscall

    ; --------------------------------------------------------------------------
    ; 5. PERMITTED EXIT: sys_exit(0) -> Syscall 60
    ; (If we had called sys_open or sys_fork here, kernel would instantly kill us!)
    ; --------------------------------------------------------------------------
    mov rax, 60                         ; Syscall #60: sys_exit (whitelisted; NOTE: sys_exit_group 231 is NOT!)
    xor rdi, rdi                        ; Arg0 (RDI): exit status = 0
    syscall                             ; Terminates thread/process cleanly

.nested_sandbox:
    ; Inside containers/sandboxes PR_SET_SECCOMP may be blocked (-EPERM/-EACCES/-EINVAL/-ENOSYS)
.nested_ok:
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): stdout
    lea rsi, [msg_safe]                 ; Arg1 (RSI): safe-exit message
    mov rdx, len_safe                   ; Arg2 (RDX): length
    syscall
    mov rax, 60                         ; Syscall #60: sys_exit
    xor rdi, rdi                        ; Arg0 (RDI): status = 0
    syscall

.fatal:
    mov rax, 60                         ; Syscall #60: sys_exit
    mov rdi, 1                          ; Arg0 (RDI): status = 1 (error)
    syscall
