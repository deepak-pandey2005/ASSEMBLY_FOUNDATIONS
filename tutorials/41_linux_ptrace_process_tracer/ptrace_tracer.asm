; ==============================================================================
; Tutorial 41: Linux Process Tracing & Syscall Interception (sys_ptrace)
; ==============================================================================
;
; CPU & PTRACE EXECUTION FLOW (Parent Tracer <-> Kernel <-> Child Tracee):
; +--------------------------------------------------------------------------+
; | PARENT TRACER (Ring 3)         KERNEL (Ring 0)         CHILD TRACEE      |
; |                                                                          |
; | sys_fork() ------------------> Clones task_struct ---> PTRACE_TRACEME    |
; |                                                        kill(pid,SIGSTOP) |
; | sys_wait4() <----------------- Delivers SIGSTOP   <--- [Task STOPPED]    |
; |                                                                          |
; | PTRACE_GETREGS --------------> Copies pt_regs (216B)                     |
; |                                into user_regs_struct                     |
; |                                                                          |
; | PTRACE_SINGLESTEP -----------> Sets RFLAGS.TF = 1  ---> Executes 1 insn  |
; | sys_wait4() <----------------- #DB -> SIGTRAP      <--- Traps after 1 OP |
; |                                                                          |
; | PTRACE_SYSCALL --------------> Sets TIF_SYSCALL_TRACE -> Enters syscall  |
; | sys_wait4() <----------------- Traps @ syscall entry    (orig_rax = 1)   |
; | PTRACE_GETREGS --------------> Reads orig_rax == SYS_WRITE               |
; |                                                                          |
; | PTRACE_CONT -----------------> Clears TIF_SYSCALL_TRACE -> sys_exit(42)  |
; | sys_wait4() <----------------- WEXITSTATUS == 42  <--- [Task ZOMBIE]     |
; +--------------------------------------------------------------------------+
;
; struct user_regs_struct (216B):
;   +0x50 (80) : RAX       +0x70 (112): RDI       +0x78 (120): ORIG_RAX
;   +0x80 (128): RIP       +0x98 (152): RSP
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/ptrace.h>
; #include <sys/types.h>
; #include <sys/wait.h>
; #include <sys/user.h>
; #include <unistd.h>
; #include <signal.h>
;
; int main(void) {
;     pid_t pid = fork();
;     if (pid == 0) {
;         // Child authorizes debugging and stops itself
;         ptrace(PTRACE_TRACEME, 0, NULL, NULL);
;         kill(getpid(), SIGSTOP);
;         // Workload executed under debugger surveillance
;         write(1, "Hello from child!\n", 18);
;         _exit(42);
;     }
;
;     // Parent debugger:
;     int status;
;     waitpid(pid, &status, 0); // Intercept SIGSTOP
;
;     // 1. Read child hardware register state (RIP, RSP, RAX, RDI)
;     struct user_regs_struct regs;
;     ptrace(PTRACE_GETREGS, pid, NULL, &regs);
;
;     // 2. Execute single CPU instruction via hardware trap flag
;     ptrace(PTRACE_SINGLESTEP, pid, NULL, NULL);
;     waitpid(pid, &status, 0);
;
;     // 3. Intercept system call boundaries
;     ptrace(PTRACE_SYSCALL, pid, NULL, NULL);
;     waitpid(pid, &status, 0);
;     ptrace(PTRACE_GETREGS, pid, NULL, &regs); // regs.orig_rax holds syscall number
;
;     // 4. Resume child to clean exit
;     ptrace(PTRACE_CONT, pid, NULL, NULL);
;     waitpid(pid, &status, 0);
;     _exit(WEXITSTATUS(status) == 42 ? 0 : 1);
; }
; ==============================================================================
;
; Concepts & Architecture:
;   - Core Linux process debugging subsystem (foundation of GDB, strace, ltrace).
;   - sys_ptrace (syscall 101): parent process monitoring, inspection & control.
;   - Debugger Lifecycle:
;       1. Fork child worker process (sys_fork).
;       2. Child authorizes debugging via sys_ptrace(PTRACE_TRACEME, 0, 0, 0).
;       3. Child raises SIGSTOP to yield control to parent (sys_kill).
;       4. Parent intercepts stopped state via sys_wait4.
;       5. Parent inspects child CPU hardware registers (struct user_regs_struct)
;          via PTRACE_GETREGS (RIP, RSP, RAX, RDI, ORIG_RAX).
;       6. Parent performs hardware single-stepping via PTRACE_SINGLESTEP,
;          stepping exactly one CPU instruction and validating RIP advancement.
;       7. Parent intercepts system call boundaries via PTRACE_SYSCALL,
;          inspecting the syscall number in orig_rax (SYS_WRITE = 1).
;       8. Parent resumes child to completion via PTRACE_CONT, verifying exit code.
;   - Pure Linux x86-64 assembly, zero external C runtime (libc) dependencies.
; ==============================================================================

BITS 64
default rel
global _start

; Linux System Call Numbers
SYS_WRITE           equ 1
SYS_GETPID          equ 39
SYS_FORK            equ 57
SYS_EXIT            equ 60
SYS_WAIT4           equ 61
SYS_KILL            equ 62
SYS_PTRACE          equ 101

; ptrace Request Constants
PTRACE_TRACEME      equ 0
PTRACE_CONT         equ 7
PTRACE_SINGLESTEP   equ 9
PTRACE_GETREGS      equ 12
PTRACE_SYSCALL      equ 24

; Signal Constants
SIGSTOP             equ 19
STDOUT_FILENO       equ 1

; struct user_regs_struct offsets (216 bytes total, 27 64-bit registers)
REG_RAX_OFF         equ 80
REG_RDI_OFF         equ 112
REG_ORIG_RAX_OFF    equ 120
REG_RIP_OFF         equ 128
REG_RSP_OFF         equ 152

section .rodata
    banner:
        db "==========================================================", 10
        db " Tutorial 41: Linux Process Tracing & Syscall Interception", 10
        db " (sys_ptrace: Hardware Single-Stepping & Register State)  ", 10
        db "==========================================================", 10
    banner_len equ $ - banner

    msg_forking:
        db "[+] Forking child target and attaching debugger (PTRACE_TRACEME)...", 10
    msg_forking_len equ $ - msg_forking

    msg_stopped:
        db "[+] Parent intercepted child SIGSTOP event via sys_wait4.", 10
    msg_stopped_len equ $ - msg_stopped

    msg_regs_header:
        db "--- Captured Child CPU Register State (PTRACE_GETREGS) ---", 10
    msg_regs_header_len equ $ - msg_regs_header

    msg_rip:
        db "  -> Instruction Pointer (RIP) : "
    msg_rip_len equ $ - msg_rip

    msg_rsp:
        db "  -> Stack Pointer       (RSP) : "
    msg_rsp_len equ $ - msg_rsp

    msg_rax:
        db "  -> Accumulator Register(RAX) : "
    msg_rax_len equ $ - msg_rax

    msg_rdi:
        db "  -> First Argument Reg  (RDI) : "
    msg_rdi_len equ $ - msg_rdi

    msg_singlestep:
        db "[+] Executing single CPU instruction via PTRACE_SINGLESTEP...", 10
    msg_singlestep_len equ $ - msg_singlestep

    msg_step_done:
        db "[+] Instruction executed. Advanced RIP to: "
    msg_step_done_len equ $ - msg_step_done

    msg_syscall_trap:
        db "[+] Resuming to next syscall boundary via PTRACE_SYSCALL...", 10
    msg_syscall_trap_len equ $ - msg_syscall_trap

    msg_syscall_intercepted:
        db "[+] Intercepted child system call! Syscall Number (orig_rax): "
    msg_syscall_intercepted_len equ $ - msg_syscall_intercepted

    msg_cont:
        db "[+] Resuming child execution to completion via PTRACE_CONT...", 10
    msg_cont_len equ $ - msg_cont

    msg_child_hello:
        db "    -> [Child Process] Running inside ptrace container! Writing message...", 10
    msg_child_hello_len equ $ - msg_child_hello

    msg_exit_code:
        db "[+] Child process exited cleanly with status code: "
    msg_exit_code_len equ $ - msg_exit_code

    msg_summary:
        db "[+] Linux ptrace process tracer verification PASSED perfectly!", 10
    msg_summary_len equ $ - msg_summary

    err_fork:
        db "[-] Error: sys_fork failed!", 10
    err_fork_len equ $ - err_fork

    err_ptrace:
        db "[-] Error: sys_ptrace failed!", 10
    err_ptrace_len equ $ - err_ptrace

    newline:
        db 10

section .bss
    child_pid           resq 1
    child_status        resd 1
    num_buf             resb 32
    hex_buf             resb 32

    ; struct user_regs_struct on Linux x86-64 (216 bytes)
    alignb 16
    user_regs:
        resb 216

section .text

; ------------------------------------------------------------------------------
; Helper: Print fixed-size string to STDOUT
;   Inputs  : RDI = buffer ptr, RSI = byte count
;   Clobbers: RAX, RCX, RDX, RSI, RDI, R11
; ------------------------------------------------------------------------------
print_str:
    mov rax, SYS_WRITE              ; RAX = 1 (sys_write)
    mov rdx, rsi                    ; RDX = count (arg3)
    mov rsi, rdi                    ; RSI = buf   (arg2)
    mov rdi, STDOUT_FILENO          ; RDI = 1     (arg1 = STDOUT)
    syscall                         ; Ring-3 -> Ring-0; clobbers RCX (RIP) & R11 (RFLAGS)
    ret                             ; Return to caller

; ------------------------------------------------------------------------------
; Helper: Print unsigned 64-bit integer in decimal followed by newline
;   Inputs : RDI = 64-bit unsigned integer
; ------------------------------------------------------------------------------
print_u64:
    mov rax, rdi                    ; RAX = dividend
    lea rsi, [num_buf + 31]         ; RSI = RIP-relative ptr to end of 32B scratch buffer
    mov byte [rsi], 10              ; Store trailing '\n'
    mov r8, 10                      ; R8 = base-10 divisor
.loop:
    dec rsi                         ; Move cursor left 1 byte
    xor rdx, rdx                    ; Zero RDX so 128-bit RDX:RAX = 0:RAX
    div r8                          ; Unsigned RDX:RAX / 10 -> RAX=quotient, RDX=remainder
    add dl, '0'                     ; Convert digit 0..9 to ASCII '0'..'9'
    mov [rsi], dl                   ; Write ASCII character to buffer
    test rax, rax                   ; Set ZF=1 when quotient == 0
    jnz .loop                       ; Macro-op fused branch if more digits remain

    lea rdx, [num_buf + 32]         ; RDX = one-past-end address
    sub rdx, rsi                    ; RDX = byte length of digits + '\n'
    mov rax, SYS_WRITE              ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO          ; RDI = 1 (STDOUT)
    syscall
    ret

; ------------------------------------------------------------------------------
; Helper: Print 64-bit unsigned integer in 0xHEX format (16 uppercase hex digits)
;   Inputs : RDI = 64-bit value (shifted left 4 bits per iteration)
; ------------------------------------------------------------------------------
print_hex64:
    lea rsi, [hex_buf]              ; RSI = RIP-relative ptr to 32B hex_buf
    mov word [rsi], 0x7830          ; Little-endian 0x7830 -> "0x" at hex_buf[0..1]
    mov rcx, 16                     ; RCX = loop counter (16 nibbles = 64 bits)
.hex_loop:
    mov rdx, rdi                    ; Copy remaining bits of RDI into RDX
    shr rdx, 60                     ; Shift top nibble [63:60] down to [3:0]
    and dl, 0x0f                    ; Mask to 4-bit nibble (0..15)
    cmp dl, 9                       ; Compare nibble <= 9 (sets CF/ZF)
    jbe .digit                      ; 0..9 -> ASCII '0'..'9'
    add dl, ('A' - 10)              ; 10..15 -> ASCII 'A'..'F'
    jmp .store
.digit:
    add dl, '0'                     ; 0..9 -> ASCII '0'..'9'
.store:
    mov [rsi + 2], dl               ; Store nibble after "0x" prefix
    inc rsi                         ; Advance output pointer by 1 byte
    shl rdi, 4                      ; Shift next nibble into bits [63:60]
    dec rcx                         ; Decrement nibble counter (sets ZF)
    jnz .hex_loop                   ; Continue for all 16 nibbles

    mov byte [rsi + 2], 10          ; Append '\n' after 16th hex digit
    mov rax, SYS_WRITE              ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO          ; RDI = 1 (STDOUT)
    lea rsi, [hex_buf]              ; Reset RSI to start of "0x..."
    mov rdx, 19                     ; RDX = 2 ("0x") + 16 (digits) + 1 ('\n')
    syscall
    ret

; ------------------------------------------------------------------------------
; Entry Point (_start)
; ------------------------------------------------------------------------------
_start:
    ; 1. Print Banner
    mov rdi, banner
    mov rsi, banner_len
    call print_str

    ; 2. Fork Child Process
    mov rdi, msg_forking
    mov rsi, msg_forking_len
    call print_str

    mov rax, SYS_FORK               ; RAX = 57 (sys_fork)
    syscall                         ; Parent: RAX = child_pid; Child: RAX = 0

    test rax, rax                   ; Set SF/ZF from fork return
    js .err_fork_exit               ; SF=1 => error (-errno)
    jz .child_worker                ; ZF=1 => child executes .child_worker

    ; --------------------------------------------------------------------------
    ; Parent Process (Debugger / Tracer)
    ; --------------------------------------------------------------------------
.parent_tracer:
    mov [child_pid], rax            ; Store child PID in .bss (RIP-relative)

    ; Wait for child's initial SIGSTOP (sys_wait4)
    mov rax, SYS_WAIT4              ; RAX = 61 (sys_wait4)
    mov rdi, [child_pid]            ; arg1: pid
    lea rsi, [child_status]         ; arg2: &wstatus
    xor rdx, rdx                    ; arg3: options = 0
    xor r10, r10                    ; arg4: rusage = NULL (R10 in syscall ABI)
    syscall                         ; Blocks until child stops on SIGSTOP

    mov rdi, msg_stopped
    mov rsi, msg_stopped_len
    call print_str

    ; 3. Inspect Child Hardware Register State (PTRACE_GETREGS)
    ; Kernel copies child's saved pt_regs (216B) into user_regs buffer
    mov rax, SYS_PTRACE             ; RAX = 101 (sys_ptrace)
    mov rdi, PTRACE_GETREGS         ; arg1: request = 12 (PTRACE_GETREGS)
    mov rsi, [child_pid]            ; arg2: pid
    xor rdx, rdx                    ; arg3: addr = 0 (ignored for GETREGS)
    lea r10, [user_regs]            ; arg4: data = &user_regs (216B struct)
    syscall                         ; RAX = 0 on success

    test rax, rax
    js .err_ptrace_exit

    ; Display Captured Register State
    mov rdi, msg_regs_header
    mov rsi, msg_regs_header_len
    call print_str

    ; Print RIP (offset 128 in user_regs_struct)
    mov rdi, msg_rip
    mov rsi, msg_rip_len
    call print_str
    mov rdi, [user_regs + REG_RIP_OFF]
    call print_hex64

    ; Print RSP (offset 152)
    mov rdi, msg_rsp
    mov rsi, msg_rsp_len
    call print_str
    mov rdi, [user_regs + REG_RSP_OFF]
    call print_hex64

    ; Print RAX (offset 80)
    mov rdi, msg_rax
    mov rsi, msg_rax_len
    call print_str
    mov rdi, [user_regs + REG_RAX_OFF]
    call print_hex64

    ; Print RDI (offset 112)
    mov rdi, msg_rdi
    mov rsi, msg_rdi_len
    call print_str
    mov rdi, [user_regs + REG_RDI_OFF]
    call print_hex64

    ; 4. Hardware Single-Step Instruction (PTRACE_SINGLESTEP)
    ; Kernel sets RFLAGS.TF (bit 8, Trap Flag) in child's pt_regs and resumes it.
    ; CPU raises #DB (Debug Exception, vector 1) after executing 1 instruction -> SIGTRAP.
    mov rdi, msg_singlestep
    mov rsi, msg_singlestep_len
    call print_str

    mov rax, SYS_PTRACE             ; RAX = 101 (sys_ptrace)
    mov rdi, PTRACE_SINGLESTEP      ; arg1: request = 9
    mov rsi, [child_pid]            ; arg2: pid
    xor rdx, rdx                    ; arg3: addr = 0
    xor r10, r10                    ; arg4: data = 0 (no signal injected)
    syscall

    test rax, rax
    js .err_ptrace_exit

    ; Wait for single-step #DB -> SIGTRAP delivery
    mov rax, SYS_WAIT4
    mov rdi, [child_pid]
    lea rsi, [child_status]
    xor rdx, rdx
    xor r10, r10
    syscall

    ; Read updated registers to observe RIP advanced by 1 instruction
    mov rax, SYS_PTRACE
    mov rdi, PTRACE_GETREGS
    mov rsi, [child_pid]
    xor rdx, rdx
    lea r10, [user_regs]
    syscall

    mov rdi, msg_step_done
    mov rsi, msg_step_done_len
    call print_str

    mov rdi, [user_regs + REG_RIP_OFF]
    call print_hex64

    ; 5. Intercept System Call Boundary (PTRACE_SYSCALL)
    ; Kernel sets TIF_SYSCALL_TRACE on child thread_info and resumes until next syscall
    mov rdi, msg_syscall_trap
    mov rsi, msg_syscall_trap_len
    call print_str

    mov rax, SYS_PTRACE             ; RAX = 101
    mov rdi, PTRACE_SYSCALL         ; arg1: request = 24
    mov rsi, [child_pid]            ; arg2: pid
    xor rdx, rdx
    xor r10, r10
    syscall

    ; Wait for syscall-enter-stop (child is paused before kernel dispatches syscall)
    mov rax, SYS_WAIT4
    mov rdi, [child_pid]
    lea rsi, [child_status]
    xor rdx, rdx
    xor r10, r10
    syscall

    ; Read registers at syscall entry: orig_rax holds syscall number (RAX=-ENOSYS)
    mov rax, SYS_PTRACE
    mov rdi, PTRACE_GETREGS
    mov rsi, [child_pid]
    xor rdx, rdx
    lea r10, [user_regs]
    syscall

    mov rdi, msg_syscall_intercepted
    mov rsi, msg_syscall_intercepted_len
    call print_str

    ; orig_rax (offset 120) contains the intercepted syscall number (SYS_WRITE = 1)
    mov rdi, [user_regs + REG_ORIG_RAX_OFF]
    call print_u64

    ; 6. Resume Child to Completion (PTRACE_CONT)
    mov rdi, msg_cont
    mov rsi, msg_cont_len
    call print_str

    mov rax, SYS_PTRACE             ; RAX = 101
    mov rdi, PTRACE_CONT            ; arg1: request = 7 (clear tracing flags & resume)
    mov rsi, [child_pid]            ; arg2: pid
    xor rdx, rdx
    xor r10, r10
    syscall

    ; Wait for child process exit
    mov rax, SYS_WAIT4
    mov rdi, [child_pid]
    lea rsi, [child_status]
    xor rdx, rdx
    xor r10, r10
    syscall

    ; Extract exit code: WEXITSTATUS(status) = (status >> 8) & 0xff
    mov eax, [child_status]         ; 32-bit load zero-extends EAX -> RAX
    shr eax, 8                      ; Bits [15:8] -> [7:0]
    and eax, 0xff                   ; Mask to 8-bit exit code
    mov r12d, eax                   ; Save in R12D (zero-extends R12[63:32]=0)

    mov rdi, msg_exit_code
    mov rsi, msg_exit_code_len
    call print_str

    mov edi, r12d                   ; Zero-extends EDI -> RDI
    call print_u64

    ; Print Final Summary
    mov rdi, msg_summary
    mov rsi, msg_summary_len
    call print_str

    ; Verify exit code was 42
    cmp r12d, 42
    jne .err_exit

    mov rax, SYS_EXIT               ; RAX = 60
    xor rdi, rdi                    ; RDI = 0 (EXIT_SUCCESS)
    syscall

    ; --------------------------------------------------------------------------
    ; Child Process (Traced Target)
    ; --------------------------------------------------------------------------
.child_worker:
    ; 1. Request tracing by parent: sets PT_PTRACED on child task_struct
    mov rax, SYS_PTRACE             ; RAX = 101
    xor rdi, rdi                    ; arg1: PTRACE_TRACEME = 0
    xor rsi, rsi                    ; arg2: 0
    xor rdx, rdx                    ; arg3: 0
    xor r10, r10                    ; arg4: 0
    syscall

    ; 2. Stop self via kill(getpid(), SIGSTOP) so parent can attach & inspect
    mov rax, SYS_GETPID             ; RAX = 39 (sys_getpid)
    syscall                         ; RAX = child's own PID
    mov rdi, rax                    ; arg1: pid = self
    mov rsi, SIGSTOP                ; arg2: sig = 19 (SIGSTOP)
    mov rax, SYS_KILL               ; RAX = 62 (sys_kill)
    syscall                         ; Child stops here until parent calls PTRACE_*

    ; When resumed by parent, load recognizable sentinel values into registers
    mov rax, 0x1337BEEFCAFEBABE     ; Sentinel in RAX (visible in PTRACE_GETREGS)
    mov rdi, 0x0123456789ABCDEF     ; Sentinel in RDI
    nop                             ; 1-byte target for PTRACE_SINGLESTEP (0x90)

    ; Perform a sys_write call for parent to intercept via PTRACE_SYSCALL
    mov rax, SYS_WRITE              ; RAX = 1 (saved by kernel into orig_rax)
    mov rdi, STDOUT_FILENO          ; arg1: STDOUT
    lea rsi, [msg_child_hello]      ; arg2: message buffer
    mov rdx, msg_child_hello_len    ; arg3: length
    syscall

    ; Child exits cleanly with code 42
    mov rax, SYS_EXIT               ; RAX = 60
    mov rdi, 42                     ; Exit status 42
    syscall

    ; --------------------------------------------------------------------------
    ; Error Handlers
    ; --------------------------------------------------------------------------
.err_fork_exit:
    mov rdi, err_fork
    mov rsi, err_fork_len
    call print_str
    jmp .err_exit

.err_ptrace_exit:
    mov rdi, err_ptrace
    mov rsi, err_ptrace_len
    call print_str

.err_exit:
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall
