; ==============================================================================
; Program: shellcode_demo.asm
; Description: Anti-debugging detection via ptrace + position-independent stack string payload
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/ptrace.h>
; #include <unistd.h>
; #include <string.h>
;
; int main(void) {
;     // 1. Anti-debugging check using ptrace
;     // If a debugger is already attached, PTRACE_TRACEME fails with -1 (EPERM)
;     long res = ptrace(PTRACE_TRACEME, 0, NULL, NULL);
;     if (res < 0) {
;         write(STDOUT_FILENO, "[!] ALERT: Active debugger (GDB/strace) detected via ptrace!\n", 61);
;     } else {
;         write(STDOUT_FILENO, "[+] No debugger detected. Running normally!\n", 44);
;     }
;
;     // 2. Position-Independent Code (PIC) stack string payload
;     // Pushing string "PWNED!\n" dynamically on the stack without any .data memory
;     char stack_str[8] = {'P', 'W', 'N', 'E', 'D', '!', '\n', '\0'};
;     write(STDOUT_FILENO, stack_str, 7);
;     write(STDOUT_FILENO, "[+] Position-Independent stack string execution verified!\n", 58);
;
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (sys_ptrace Anti-Debug & PIC Stack-String Layout):
; ------------------------------------------------------------------------------
;   [1] Anti-Debug Check via sys_ptrace (RAX = 101):
;       Note: Linux syscall ABI uses R10 for arg4 (NOT RCX, because CPU
;       clobbers RCX with return RIP during SYSCALL!).
;
;       User (Ring 3)                            Kernel (Ring 0)
;       RAX=101, RDI=0(TRACEME),                 Checks task->ptrace flag:
;       RSI=0, RDX=0, R10=0       --syscall-->   - Already traced -> RAX = -EPERM
;                                                - Not traced     -> RAX = 0
;       [ cmp rax, 0 / jl .debugger_found ]
;
;   [2] PIC Stack-String Construction (Zero .data references):
;       Stack grows DOWNWARD (RSP -= 8 per push):
;       High Addr
;       +-------------------------------------------+
;       | [RSP + 8]: 0x0000000000000000 (push 0)    | <-- Null terminator
;       +-------------------------------------------+
;       | [RSP + 0]: 'P','W','N','E','D','!','\n',0 | <-- push 0x0A2144454E5750
;       +-------------------------------------------+     (Little-Endian!)
;         ^
;        RSP  ---> passed directly as RSI to sys_write(1, RSP, 7)
;       After syscall: [ add rsp, 16 ] reclaims both 8-byte stack slots.
; ==============================================================================

section .data
    msg_normal: db "[+] No debugger detected. Running normally!", 10
    len_normal: equ $ - msg_normal

    msg_debug:  db "[!] ALERT: Active debugger (GDB/strace) detected via ptrace!", 10
    len_debug:  equ $ - msg_debug

    msg_pic:    db "[+] Position-Independent stack string execution verified!", 10
    len_pic:    equ $ - msg_pic

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. ANTI-DEBUGGING: sys_ptrace(PTRACE_TRACEME=0, pid=0, addr=0, data=0)
    ; Syscall: 101
    ; If a debugger is already attached, ptrace fails and returns -1 (EPERM)!
    ; C equivalent: if (ptrace(PTRACE_TRACEME, 0, NULL, NULL) < 0) goto debugger_found;
    ; --------------------------------------------------------------------------
    mov rax, 101                ; RAX = 101 (sys_ptrace)
    xor rdi, rdi                ; RDI = 0 (PTRACE_TRACEME; arg1)
    xor rsi, rsi                ; RSI = 0 (pid = 0; arg2)
    xor rdx, rdx                ; RDX = 0 (addr = NULL; arg3)
    xor r10, r10                ; R10 = 0 (data = NULL; arg4 uses R10 in Linux syscall ABI)
    syscall                     ; Ring-3 -> Ring-0; returns 0 (ok) or -EPERM (< 0) in RAX

    cmp rax, 0                  ; Compare signed RAX against 0; updates SF, OF, ZF
    jl .debugger_found          ; Branch if SF != OF (RAX < 0: debugger already tracing process)

    ; No debugger attached
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_normal]       ; RSI = pointer to msg_normal
    mov rdx, len_normal         ; RDX = byte length
    syscall                     ; Ring-3 -> Ring-0 kernel transition
    jmp .run_pic_payload        ; Skip debugger-detected branch

.debugger_found:
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_debug]        ; RSI = pointer to msg_debug
    mov rdx, len_debug          ; RDX = byte length
    syscall                     ; Ring-3 -> Ring-0 kernel transition

.run_pic_payload:
    ; --------------------------------------------------------------------------
    ; 2. POSITION-INDEPENDENT CODE (PIC) DEMO:
    ; Pushing string dynamically onto the stack without referencing any .data symbols!
    ; String: "PWNED!\n\0" (8 bytes: 'P', 'W', 'N', 'E', 'D', '!', 10, 0)
    ; Hex: 0x000A2144454E5750
    ; C equivalent: char stack_str[8] = "PWNED!\n"; write(1, stack_str, 7);
    ; --------------------------------------------------------------------------
    xor rax, rax                ; RAX = 0 (also clears upper bits)
    push rax                    ; RSP -= 8; [RSP] = 0x0000000000000000 (null terminator)

    mov rax, 0x0A2144454E5750   ; 64-bit immediate: '\0','\n','!','D','E','N','W','P' (LE in memory)
    push rax                    ; RSP -= 8; [RSP] = "PWNED!\n\0" at lowest stack address

    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    mov rsi, rsp                ; RSI = RSP (points directly to "PWNED!\n" on stack; 100% PIC!)
    mov rdx, 7                  ; RDX = 7 bytes ("PWNED!\n")
    syscall                     ; Ring-3 -> Ring-0; prints stack string

    add rsp, 16                 ; Reclaim 16 bytes (2 pushes) from stack -> restores RSP

    ; Print confirmation
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_pic]          ; RSI = pointer to msg_pic
    mov rdx, len_pic            ; RDX = byte length
    syscall                     ; Ring-3 -> Ring-0

    ; Clean exit
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit code 0)
    syscall                     ; Terminate process
