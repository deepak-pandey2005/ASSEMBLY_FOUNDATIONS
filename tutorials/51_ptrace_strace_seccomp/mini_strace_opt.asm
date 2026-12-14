; ==============================================================================
; tutorials/51_ptrace_strace_seccomp/mini_strace_opt.asm
; Pure x86-64 Assembly Mini-Strace (ptrace PTRACE_SYSCALL + PTRACE_GETREGS)
; Forks a child, intercepts its sys_write(1) & sys_exit(60) syscalls!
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
    mov eax, SYS_FORK
    syscall
    test eax, eax
    jz .child

    mov r12d, eax                       ; child pid
    xor r13d, r13d                      ; syscall count
.trace_lp:
    mov eax, SYS_WAIT4
    mov edi, r12d
    lea rsi, [rel status]
    xor edx, edx
    xor r10d, r10d
    syscall
    ; Check WIFEXITED: (status & 0x7F) == 0
    mov eax, [rel status]
    and eax, 0x7F
    jz .done

    ; Inspect child registers via PTRACE_GETREGS
    mov eax, SYS_PTRACE
    mov edi, PTRACE_GETREGS
    mov esi, r12d
    xor edx, edx
    lea r10, [rel regs]
    syscall
    inc r13d

    ; Resume until next syscall entry/exit
    mov eax, SYS_PTRACE
    mov edi, PTRACE_SYSCALL
    mov esi, r12d
    xor edx, edx
    xor r10d, r10d
    syscall
    jmp .trace_lp

.done:
    cmp r13d, 2
    jl .fail
    WRITE_FD STDOUT, msg_hit, len_hit
    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0
.fail:
    EXIT_CODE 1

.child:
    mov eax, SYS_PTRACE
    mov edi, PTRACE_TRACEME
    xor esi, esi
    xor edx, edx
    xor r10d, r10d
    syscall
    ; Stop self (SIGSTOP=19) so parent's wait4 + PTRACE_SYSCALL intercepts our syscalls
    mov eax, 39                         ; sys_getpid
    syscall
    mov edi, eax
    mov esi, 19                         ; SIGSTOP
    mov eax, 62                         ; sys_kill
    syscall

    WRITE_FD STDOUT, child_msg, child_len
    EXIT_CODE 0
