; ==============================================================================
; tutorials/51_ptrace_strace_seccomp/mini_strace_opt.asm
; Pure x86-64 Assembly Mini-Strace (ptrace PTRACE_SYSCALL + PTRACE_GETREGS)
; Forks a child, intercepts its sys_write(1) & sys_exit(60) syscalls!
; ==============================================================================
;
; MINI-STRACE SYSCALL INTERCEPTION LOOP (Parent Tracer <-> Kernel <-> Child):
; +----------------------------------------------------------------------------+
; | sys_fork() (RAX=57)                                                        |
; |   +-- Child (RAX=0): PTRACE_TRACEME -> kill(getpid(), SIGSTOP)             |
; |   |                  -> sys_write(child_msg) -> sys_exit(0)                |
; |   +-- Parent (R12D=child_pid, R13D=stop_count=0):                          |
; |         .trace_lp:                                                         |
; |           1. sys_wait4(R12D, &status, 0, 0)                                |
; |           2. WIFEXITED? `(status & 0x7F) == 0` -> if exited, goto .done    |
; |           3. PTRACE_GETREGS -> copies 216B pt_regs (orig_rax @ +120)       |
; |              R13D++                                                        |
; |           4. PTRACE_SYSCALL -> kernel sets TIF_SYSCALL_TRACE & resumes     |
; |              child until next syscall entry/exit -> loop to .trace_lp      |
; |         .done: verify R13D >= 2 stops -> print summary & sys_exit(0)       |
; +----------------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

%define SYS_WAIT4       61
%define SYS_PTRACE      101
%define PTRACE_TRACEME  0
%define PTRACE_GETREGS  12
%define PTRACE_SYSCALL  24

section .data
    child_msg: db "[child] hello from traced child!", 10
    child_len: equ $ - child_msg
    msg_hit:   db "[+] [MINI-STRACE] Intercepted child syscall via PTRACE_SYSCALL!", 10
    len_hit:   equ $ - msg_hit
    msg_done:  db "[+] [MINI-STRACE] Child exited cleanly!", 10
    len_done:  equ $ - msg_done

section .bss
    status: resd 1
    regs:   resb 216                    ; struct user_regs_struct (orig_rax at +120)

section .text
global _start
_start:
    mov eax, SYS_FORK               ; RAX = 57 (32-bit write zero-extends RAX[63:32]=0)
    syscall                         ; Fork: parent gets child_pid > 0, child gets 0
    test eax, eax                   ; Update ZF/SF from return value
    jz .child                       ; ZF=1 => child process

    mov r12d, eax                   ; R12D = child PID (callee-saved, zero-extends R12)
    xor r13d, r13d                  ; R13D = 0 (intercepted stop counter)
.trace_lp:
    mov eax, SYS_WAIT4              ; RAX = 61 (sys_wait4)
    mov edi, r12d                   ; arg1 (RDI) = child PID
    lea rsi, [rel status]           ; arg2 (RSI) = &status (32-bit wstatus)
    xor edx, edx                    ; arg3 (RDX) = 0 (options)
    xor r10d, r10d                  ; arg4 (R10) = 0 (rusage = NULL; R10 in syscall ABI)
    syscall                         ; Sleep until child stops or exits
    ; Check WIFEXITED(status): low 7 bits (WTERMSIG) == 0 means normal exit
    mov eax, [rel status]           ; Load 32-bit wstatus
    and eax, 0x7F                   ; Mask WTERMSIG bits [6:0]
    jz .done                        ; ZF=1 => child exited normally

    ; Inspect child registers via PTRACE_GETREGS (copies 216B user_regs_struct)
    mov eax, SYS_PTRACE             ; RAX = 101 (sys_ptrace)
    mov edi, PTRACE_GETREGS         ; arg1 = 12 (PTRACE_GETREGS)
    mov esi, r12d                   ; arg2 = child PID
    xor edx, edx                    ; arg3 = 0 (ignored)
    lea r10, [rel regs]             ; arg4 = &regs (orig_rax at +120)
    syscall
    inc r13d                        ; Increment intercepted event count

    ; Resume child until next syscall entry/exit (sets TIF_SYSCALL_TRACE)
    mov eax, SYS_PTRACE             ; RAX = 101
    mov edi, PTRACE_SYSCALL         ; arg1 = 24 (PTRACE_SYSCALL)
    mov esi, r12d                   ; arg2 = child PID
    xor edx, edx
    xor r10d, r10d
    syscall
    jmp .trace_lp                   ; Loop back to wait4

.done:
    cmp r13d, 2                     ; Expect at least 2 ptrace stops (SIGSTOP + syscalls)
    jl .fail
    WRITE_FD STDOUT, msg_hit, len_hit
    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0
.fail:
    EXIT_CODE 1

.child:
    mov eax, SYS_PTRACE             ; RAX = 101
    mov edi, PTRACE_TRACEME         ; arg1 = 0 (authorize parent tracing)
    xor esi, esi
    xor edx, edx
    xor r10d, r10d
    syscall
    ; Stop self (SIGSTOP=19) so parent's wait4 + PTRACE_SYSCALL intercepts our syscalls
    mov eax, 39                     ; sys_getpid
    syscall                         ; RAX = child's own PID
    mov edi, eax                    ; arg1 = self PID
    mov esi, 19                     ; arg2 = SIGSTOP (19)
    mov eax, 62                     ; sys_kill
    syscall                         ; Child stops; parent wakes from wait4

    WRITE_FD STDOUT, child_msg, child_len ; Traced sys_write(1, ...)
    EXIT_CODE 0                           ; Traced sys_exit(0)
