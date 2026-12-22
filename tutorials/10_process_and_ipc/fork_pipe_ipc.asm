; ==============================================================================
; Program: fork_pipe_ipc.asm
; Description: Process creation via fork() and Inter-Process Communication via pipe()
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — sys_pipe + sys_fork (Copy-on-Write) & Kernel Pipe IPC:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 1. sys_pipe(pipefds): Kernel creates ring buffer; [0]=r_fd, [1]=w_fd    │
;   │ 2. sys_fork():        Kernel clones task_struct + COW page tables:      │
;   │                                                                         │
;   │      [Parent: RAX = child_pid > 0]        [Child: RAX = 0]              │
;   │        │ cmp rax, 0; je .child_code         │ cmp rax, 0; je (TAKEN)    │
;   │        ▼ (fall-through)                     ▼                           │
;   │      close(pipefds[1])                    close(pipefds[0])             │
;   │      read(pipefds[0], read_buf, 128) <═══ write(pipefds[1], msg, len)   │
;   │        │ (blocks until data)                │ (wakes parent waitqueue)  │
;   │        ▼                                    ▼                           │
;   │      write(1, "[Parent received]: ")      close(pipefds[1])             │
;   │      write(1, read_buf, bytes_in)         sys_exit(0)                   │
;   │      sys_wait4(-1, 0, 0, 0) <── reaps zombie child                      │
;   │      sys_exit(0)                                                        │
;   └─────────────────────────────────────────────────────────────────────────┘
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <sys/wait.h>
; #include <string.h>
;
; int main(void) {
;     int pipefds[2];
;     pipe(pipefds); // pipefds[0] = read fd, pipefds[1] = write fd
;
;     pid_t pid = fork();
;     if (pid == 0) {
;         // --- CHILD PROCESS ---
;         close(pipefds[0]); // Close unused read-end
;         const char msg[] = "Hello from Child process across the kernel pipe!\n";
;         write(pipefds[1], msg, sizeof(msg) - 1);
;         close(pipefds[1]);
;         _exit(0);
;     } else {
;         // --- PARENT PROCESS ---
;         close(pipefds[1]); // Close unused write-end
;         char read_buf[128];
;         ssize_t bytes_in = read(pipefds[0], read_buf, sizeof(read_buf));
;         close(pipefds[0]);
;
;         write(STDOUT_FILENO, "[Parent received]: ", 19);
;         if (bytes_in > 0) {
;             write(STDOUT_FILENO, read_buf, bytes_in);
;         }
;         waitpid(pid, NULL, 0); // Wait for child
;         _exit(0);
;     }
; }
; ==============================================================================

section .data
    msg_child:  db "Hello from Child process across the kernel pipe!", 10
    len_child:  equ $ - msg_child

    parent_hdr: db "[Parent received]: "
    parent_len: equ $ - parent_hdr

section .bss
    pipefds:   resd 2           ; pipefds[0] = read fd, pipefds[1] = write fd (4 bytes each)
    read_buf:  resb 128
    bytes_in:  resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. CREATE PIPE
    ; C equivalent: int pipefds[2]; pipe(pipefds);
    ; --------------------------------------------------------------------------
    mov rax, 22                 ; RAX = SYS_pipe (22)
    mov rdi, pipefds            ; RDI = &pipefds[0] (2 x 32-bit int array in .bss)
    syscall                     ; Ring-3 -> Ring-0: kernel populates pipefds[0] (read) & [1] (write)

    ; --------------------------------------------------------------------------
    ; 2. FORK PROCESS
    ; C equivalent: pid_t pid = fork();
    ; --------------------------------------------------------------------------
    mov rax, 57                 ; RAX = SYS_fork (57)
    syscall                     ; Ring-3 -> Ring-0: clones process; RAX=child_pid in parent, 0 in child

    cmp rax, 0                  ; Virtual sub (RAX - 0): sets ZF=1 in child, ZF=0 in parent
    je  .child_code             ; Child branches to .child_code; parent falls through
    ; Otherwise, pid > 0 (child PID), we are in the parent!

.parent_code:
    ; --------------------------------------------------------------------------
    ; PARENT PROCESS LOGIC
    ; C equivalent:
    ;   close(pipefds[1]);
    ;   ssize_t bytes_in = read(pipefds[0], read_buf, 128);
    ;   close(pipefds[0]);
    ; --------------------------------------------------------------------------
    ; Close unused write-end in parent
    mov rax, 3                  ; RAX = SYS_close (3)
    mov edi, [pipefds + 4]      ; EDI = pipefds[1] (32-bit fd load zero-extends RDI[63:32])
    syscall                     ; Ring-3 -> Ring-0: close write end so EOF works properly

    ; Read message sent by child from read-end
    mov rax, 0                  ; RAX = SYS_read (0)
    mov edi, [pipefds]          ; EDI = pipefds[0] (32-bit read-end fd, zero-extends RDI)
    mov rsi, read_buf           ; RSI = &read_buf[0]
    mov rdx, 128                ; RDX = max bytes (128)
    syscall                     ; Ring-3 -> Ring-0: sleeps until child writes; RAX = bytes read
    mov [bytes_in], rax         ; Save byte count -> .bss[bytes_in]

    ; Print parent header "[Parent received]: "
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, parent_hdr         ; RSI = &parent_hdr[0]
    mov rdx, parent_len         ; RDX = 19 bytes
    syscall                     ; Ring-3 -> Ring-0: writes header to stdout

    ; Print message received through pipe
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, read_buf           ; RSI = &read_buf[0]
    mov rdx, [bytes_in]         ; RDX = bytes_in (loaded from .bss)
    syscall                     ; Ring-3 -> Ring-0: writes child's message to stdout

    ; Close read-end
    mov rax, 3                  ; RAX = SYS_close (3)
    mov edi, [pipefds]          ; EDI = pipefds[0] (zero-extends RDI)
    syscall                     ; Ring-3 -> Ring-0: closes read end

    ; Wait for child to exit: sys_wait4(-1, 0, 0, 0)
    ; C equivalent: wait(NULL);
    mov rax, 61                 ; RAX = SYS_wait4 (61)
    mov rdi, -1                 ; RDI = -1 (wait for any child process)
    xor rsi, rsi                ; RSI = NULL (ignore exit status)
    xor rdx, rdx                ; RDX = 0 (options)
    xor r10, r10                ; R10 = NULL (rusage; note R10 is 4th syscall arg!)
    syscall                     ; Ring-3 -> Ring-0: blocks until child exits, reaps zombie

    ; Parent exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0: parent terminates

.child_code:
    ; --------------------------------------------------------------------------
    ; CHILD PROCESS LOGIC
    ; C equivalent:
    ;   close(pipefds[0]);
    ;   write(pipefds[1], msg_child, len_child);
    ;   close(pipefds[1]);
    ;   _exit(0);
    ; --------------------------------------------------------------------------
    ; Close unused read-end in child
    mov rax, 3                  ; RAX = SYS_close (3)
    mov edi, [pipefds]          ; EDI = pipefds[0] (zero-extends RDI)
    syscall                     ; Ring-3 -> Ring-0: child closes unused read end

    ; Write message to pipe write-end
    mov rax, 1                  ; RAX = SYS_write (1)
    mov edi, [pipefds + 4]      ; EDI = pipefds[1] (write-end fd, zero-extends RDI)
    mov rsi, msg_child          ; RSI = &msg_child[0]
    mov rdx, len_child          ; RDX = 49 bytes
    syscall                     ; Ring-3 -> Ring-0: copies bytes into kernel pipe buffer

    ; Close write-end
    mov rax, 3                  ; RAX = SYS_close (3)
    mov edi, [pipefds + 4]      ; EDI = pipefds[1]
    syscall                     ; Ring-3 -> Ring-0: closes write end (signals EOF to reader)

    ; Child exit
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0: child terminates -> sends SIGCHLD to parent
