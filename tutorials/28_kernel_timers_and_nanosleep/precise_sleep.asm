; ==============================================================================
; Program: precise_sleep.asm
; Description: High-resolution process sleep using sys_nanosleep (Syscall 35)
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <time.h>
; #include <unistd.h>
;
; int main(void) {
;     write(STDOUT_FILENO, "[+] Sleeping for 50 milliseconds via sys_nanosleep...\n", 53);
;
;     // struct timespec { time_t tv_sec; long tv_nsec; };
;     struct timespec req;
;     req.tv_sec = 0;
;     req.tv_nsec = 50000000; // 50,000,000 nanoseconds = 50 milliseconds
;
;     nanosleep(&req, NULL);
;
;     write(STDOUT_FILENO, "[+] Woke up from sys_nanosleep! Scheduler yielded cleanly.\n", 58);
;     _exit(0);
; }
; ==============================================================================
;
; CPU & KERNEL HRTIMER EXECUTION VISUALIZATION:
;
;   User Space (Ring 3)                 Kernel Space (Ring 0 / hrtimer)
;   +-------------------------------+   +------------------------------------+
;   | .data: sleep_time (16 bytes)  |   |                                    |
;   |   +0: tv_sec  = 0             |   |                                    |
;   |   +8: tv_nsec = 50,000,000    |   |                                    |
;   +-------------------------------+   |                                    |
;   | RAX=35, RDI=&sleep_time, RSI=0|   |                                    |
;   | syscall (saves RIP->RCX,      |==>| sys_nanosleep(req, NULL):          |
;   |          RFLAGS->R11)         |   |  1. copy_from_user(&ts, req, 16)   |
;   +-------------------------------+   |  2. Arm hrtimer (now + 50ms)       |
;   | [Thread descheduled; CPU runs |   |  3. Task state = TASK_INTERRUPTIBLE|
;   |  other tasks or enters C-state|   |  4. schedule() yields CPU          |
;   |  via HLT/MWAIT]               |   |  ... 50ms later: APIC timer IRQ ...|
;   +-------------------------------+   |  5. hrtimer callback wakes task    |
;   | Resumes after syscall: RAX=0  |<==| sysretq restores RIP/RFLAGS, CPL=3 |
;   +-------------------------------+   +------------------------------------+
; ==============================================================================

section .data
    msg_start: db "[+] Sleeping for 50 milliseconds via sys_nanosleep...", 10 ; Startup banner + '\n'
    len_start: equ $ - msg_start        ; Assemble-time constant: byte length of msg_start

    msg_done:  db "[+] Woke up from sys_nanosleep! Scheduler yielded cleanly.", 10 ; Wakeup banner + '\n'
    len_done:  equ $ - msg_done         ; Assemble-time constant: byte length of msg_done

    ; struct timespec (16 bytes, 8-byte aligned for optimal kernel copy_from_user):
    ;   offset +0: int64_t tv_sec  (seconds)
    ;   offset +8: int64_t tv_nsec (nanoseconds: 0..999,999,999; 50,000,000 ns = 50 ms)
    align 8
    sleep_time:
        dq 0                            ; tv_sec = 0 seconds
        dq 50000000                     ; tv_nsec = 50,000,000 ns (50 milliseconds)

section .text
global _start

_start:
    ; 1. Print sleep start message
    ; C equivalent: write(1, msg_start, len_start);
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): fd = 1 (STDOUT_FILENO)
    lea rsi, [msg_start]                ; Arg1 (RSI): pointer to msg_start buffer
    mov rdx, len_start                  ; Arg2 (RDX): byte count to write
    syscall                             ; Ring 3 -> Ring 0; clobbers RCX & R11; RAX = bytes written

    ; --------------------------------------------------------------------------
    ; 2. CALL SYS_NANOSLEEP: sys_nanosleep(req, rem)
    ; Syscall: 35
    ; C equivalent: nanosleep(&sleep_time, NULL);
    ; --------------------------------------------------------------------------
    mov rax, 35                         ; Syscall #35: sys_nanosleep
    lea rdi, [sleep_time]               ; Arg0 (RDI): const struct timespec *req
    xor rsi, rsi                        ; Arg1 (RSI): rem = NULL (0); zero-latency dependency break
    syscall                             ; Ring 3 -> Ring 0: kernel arms hrtimer & yields CPU for 50ms
                                        ; Returns RAX = 0 on full sleep, or -EINTR if interrupted by signal

    ; 3. Print wake-up confirmation
    ; C equivalent: write(1, msg_done, len_done);
    mov rax, 1                          ; Syscall #1: sys_write
    mov rdi, 1                          ; Arg0 (RDI): fd = 1 (STDOUT_FILENO)
    lea rsi, [msg_done]                 ; Arg1 (RSI): pointer to msg_done buffer
    mov rdx, len_done                   ; Arg2 (RDX): byte count to write
    syscall                             ; Ring 3 -> Ring 0; prints wake-up message

    ; Clean Exit
    ; C equivalent: _exit(0);
    mov rax, 60                         ; Syscall #60: sys_exit
    xor rdi, rdi                        ; Arg0 (RDI): status = 0 (EXIT_SUCCESS)
    syscall                             ; Ring 3 -> Ring 0; terminates process (never returns)
