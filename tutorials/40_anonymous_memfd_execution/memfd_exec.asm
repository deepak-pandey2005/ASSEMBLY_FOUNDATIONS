; ==============================================================================
; Tutorial 40: Anonymous In-Memory Execution (sys_memfd_create & sys_execveat)
; ==============================================================================
;
; CPU & KERNEL EXECUTION FLOW (Ring-3 Userland <---> Ring-0 Kernel):
; +--------------------------------------------------------------------------+
; | RING 3 (Parent Process)              RING 0 (Linux Kernel)               |
; |                                                                          |
; |  1. sys_memfd_create(rax=319) -----> Allocates tmpfs/shmem inode in RAM  |
; |     rdi="anon_elf", rsi=2     <----- Returns fd in RAX (no disk path)    |
; |                                                                          |
; |  2. sys_write(rax=1)          -----> Copies 242B handcrafted ELF64 into  |
; |     rdi=fd, rsi=elf_payload          anonymous page cache                |
; |                                                                          |
; |  3. sys_fcntl(rax=72)         -----> Locks inode: F_SEAL_WRITE|SHRINK|   |
; |     rsi=F_ADD_SEALS (1033)           GROW (immutable RAM executable)     |
; |                                                                          |
; |  4. sys_fork(rax=57)          -----> Clones task_struct + COW page table |
; |     +-------------------------+------+---------------------------+       |
; |     | Parent (RAX = child_pid)|      | Child (RAX = 0)           |       |
; |     v                         |      v                           |       |
; |  5a. sys_wait4(rax=61)        |   5b. sys_execveat(rax=322)      |       |
; |      Blocks until child exits |       rdi=fd, r8=AT_EMPTY_PATH   |       |
; |                               |       Kernel parses ELF64 header |       |
; |                               |       Maps PT_LOAD @ 0x400000    |       |
; |                               |       Jumps RIP -> 0x400078      |       |
; |                               |       Child prints & sys_exit(42)|       |
; |  6. WEXITSTATUS -> 42         |<----- Kernel wakes parent w/ 42  |       |
; +--------------------------------------------------------------------------+
;
; Note: Every `syscall` instruction saves RIP->RCX, RFLAGS->R11, switches
; CPL 3->0 via IA32_LSTAR MSR, and returns result in RAX (negative = -errno).
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #define _GNU_SOURCE
; #include <sys/mman.h>
; #include <fcntl.h>
; #include <unistd.h>
; #include <sys/wait.h>
; #include <sys/syscall.h>
;
; int main(void) {
;     // 1. Create anonymous in-memory file descriptor with sealing enabled
;     int fd = syscall(SYS_memfd_create, "anon_elf", MFD_ALLOW_SEALING);
;
;     // 2. Write handcrafted 64-bit ELF binary into RAM
;     write(fd, elf_payload, sizeof(elf_payload));
;
;     // 3. Seal the in-memory binary to make it immutable
;     fcntl(fd, F_ADD_SEALS, F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW);
;
;     // 4. Fork child process to execute the in-memory payload
;     pid_t pid = fork();
;     if (pid == 0) {
;         char *argv[] = {"[anon_payload]", NULL};
;         char *envp[] = {NULL};
;         // Execute directly from open file descriptor (0 disk footprints)
;         syscall(SYS_execveat, fd, "", argv, envp, AT_EMPTY_PATH);
;         _exit(1);
;     }
;
;     // 5. Parent waits for child and validates exit code 42
;     int status;
;     waitpid(pid, &status, 0);
;     close(fd);
;     _exit(WEXITSTATUS(status) == 42 ? 0 : 1);
; }
; ==============================================================================
;
; Concepts Covered:
;   - In-memory execution without touching the disk or filesystem.
;   - sys_memfd_create (syscall 319): creating an anonymous RAM file descriptor.
;   - sys_fcntl (syscall 72): sealing file descriptors (F_ADD_SEALS).
;   - Handcrafted 64-bit ELF executable binary structure and execution.
;   - sys_execveat (syscall 322) with AT_EMPTY_PATH (0x1000): executing directly
;     from an open file descriptor without specifying a path.
;   - sys_fork (syscall 57) & sys_wait4 (syscall 61): process management.
;   - Pure assembly, zero libc dependencies, 100% Linux x86-64 syscalls.
; ==============================================================================

BITS 64
default rel
global _start

; Linux System Call Numbers
SYS_WRITE           equ 1
SYS_CLOSE           equ 3
SYS_FORK            equ 57
SYS_EXIT            equ 60
SYS_WAIT4           equ 61
SYS_FCNTL           equ 72
SYS_MEMFD_CREATE    equ 319
SYS_EXECVEAT        equ 322

; Constants
STDOUT_FILENO       equ 1
MFD_ALLOW_SEALING   equ 2
F_ADD_SEALS         equ 1033
F_SEAL_SEAL         equ 1
F_SEAL_SHRINK       equ 2
F_SEAL_GROW         equ 4
F_SEAL_WRITE        equ 8
AT_EMPTY_PATH       equ 0x1000

section .rodata
    banner:
        db "==========================================================", 10
        db " Tutorial 40: Anonymous In-Memory Binary Execution        ", 10
        db " (sys_memfd_create & sys_execveat - Zero Disk Footprints) ", 10
        db "==========================================================", 10
    banner_len equ $ - banner

    msg_create:
        db "[+] Calling sys_memfd_create(name='anon_elf', flags=MFD_ALLOW_SEALING)...", 10
    msg_create_len equ $ - msg_create

    msg_created_fd:
        db "[+] Successfully allocated anonymous RAM memfd: "
    msg_created_fd_len equ $ - msg_created_fd

    msg_writing:
        db "[+] Writing handcrafted 64-bit ELF binary into anonymous RAM descriptor...", 10
    msg_writing_len equ $ - msg_writing

    msg_written:
        db "[+] Successfully wrote payload bytes into memory (zero disk I/O): "
    msg_written_len equ $ - msg_written

    msg_sealing:
        db "[+] Applying kernel file seals (F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW)...", 10
    msg_sealing_len equ $ - msg_sealing

    msg_sealed:
        db "[+] In-memory ELF sealed as immutable.", 10
    msg_sealed_len equ $ - msg_sealed

    msg_forking:
        db "[+] Forking child to invoke sys_execveat(fd, '', argv, envp, AT_EMPTY_PATH)...", 10
    msg_forking_len equ $ - msg_forking

    msg_parent_wait:
        db "[+] Parent waiting for anonymous child execution...", 10
    msg_parent_wait_len equ $ - msg_parent_wait

    msg_parent_success:
        db "[+] Child exited cleanly with expected return code: "
    msg_parent_success_len equ $ - msg_parent_success

    msg_summary:
        db "[+] Anonymous memory execution test passed with 0 disk footprints!", 10
    msg_summary_len equ $ - msg_summary

    err_memfd:
        db "[-] Error: sys_memfd_create failed!", 10
    err_memfd_len equ $ - err_memfd

    err_write:
        db "[-] Error: sys_write to memfd failed!", 10
    err_write_len equ $ - err_write

    err_fcntl:
        db "[-] Error: sys_fcntl F_ADD_SEALS failed!", 10
    err_fcntl_len equ $ - err_fcntl

    err_fork:
        db "[-] Error: sys_fork failed!", 10
    err_fork_len equ $ - err_fork

    err_execveat:
        db "[-] Error: sys_execveat failed inside child process!", 10
    err_execveat_len equ $ - err_execveat

    newline:
        db 10

    memfd_name:
        db "anon_elf", 0

    empty_path:
        db 0

    child_arg0:
        db "[anon_payload]", 0

    ; Child argv array: [child_arg0, NULL]
    align 8
    child_argv:
        dq child_arg0
        dq 0

    ; Child envp array: [NULL]
    align 8
    child_envp:
        dq 0

    ; --------------------------------------------------------------------------
    ; Handcrafted 64-bit Minimalist Executable ELF Binary
    ; Size: 242 bytes
    ; Entry Point: 0x400078
    ; Behavior:
    ;   1. Prints confirmation message to STDOUT via sys_write.
    ;   2. Exits with return code 42 via sys_exit.
    ; --------------------------------------------------------------------------
    align 16
    elf_payload:
        ; --- ELF Header (64 bytes) ---
        db 0x7f, "ELF"                      ; e_ident[EI_MAG0..3]: Magic number
        db 2                                ; e_ident[EI_CLASS]: 2 = 64-bit Architecture
        db 1                                ; e_ident[EI_DATA]: 1 = 2's complement, little-endian
        db 1                                ; e_ident[EI_VERSION]: 1 = Current ELF version
        db 0                                ; e_ident[EI_OSABI]: 0 = System V UNIX
        times 8 db 0                        ; e_ident[EI_PAD]: 8 bytes reserved padding
        dw 2                                ; e_type: 2 = ET_EXEC (Executable file)
        dw 0x3e                             ; e_machine: 0x3e = Advanced Micro Devices X86-64
        dd 1                                ; e_version: 1 = Current version
        dq 0x400078                         ; e_entry: Virtual address entry point (_start)
        dq 0x40                             ; e_phoff: Program header offset (64 bytes from start)
        dq 0                                ; e_shoff: Section header offset (none)
        dd 0                                ; e_flags: Processor-specific flags
        dw 64                               ; e_ehsize: ELF header size (64 bytes)
        dw 56                               ; e_phentsize: Program header entry size (56 bytes)
        dw 1                                ; e_phnum: Number of program header entries (1)
        dw 0                                ; e_shentsize: Section header entry size (0)
        dw 0                                ; e_shnum: Number of section header entries (0)
        dw 0                                ; e_shstrndx: Section name string table index (none)

        ; --- Program Header 1: PT_LOAD segment (56 bytes, starts at offset 0x40) ---
        dd 1                                ; p_type: 1 = PT_LOAD (Loadable segment)
        dd 7                                ; p_flags: 7 = PF_R | PF_W | PF_X (Read/Write/Exec)
        dq 0                                ; p_offset: File offset of segment (0)
        dq 0x400000                         ; p_vaddr: Virtual address to load into memory
        dq 0x400000                         ; p_paddr: Physical address (ignored)
        dq 242                              ; p_filesz: Segment size in file (242 bytes)
        dq 242                              ; p_memsz: Segment size in memory (242 bytes)
        dq 0x1000                           ; p_align: Alignment (4096 bytes)

        ; --- Payload Code (_start at virtual address 0x400078, offset 120 / 0x78) ---
        ; Instruction sequence:
        ;   mov eax, 1                      ; sys_write
        ;   mov edi, 1                      ; fd = STDOUT
        ;   mov rsi, 0x40009d               ; buffer address (message string)
        ;   mov edx, 85                     ; message length
        ;   syscall
        ;   mov eax, 60                     ; sys_exit
        ;   mov edi, 42                     ; exit code 42
        ;   syscall
        db 0xb8, 0x01, 0x00, 0x00, 0x00     ; mov eax, 1
        db 0xbf, 0x01, 0x00, 0x00, 0x00     ; mov edi, 1
        db 0x48, 0x8d, 0x34, 0x25           ; lea rsi, [0x40009d]
        dd 0x0040009d
        db 0xba, 0x55, 0x00, 0x00, 0x00     ; mov edx, 85
        db 0x0f, 0x05                       ; syscall (sys_write)
        db 0xb8, 0x3c, 0x00, 0x00, 0x00     ; mov eax, 60
        db 0xbf, 0x2a, 0x00, 0x00, 0x00     ; mov edi, 42
        db 0x0f, 0x05                       ; syscall (sys_exit)

        ; --- Payload Data (String at virtual address 0x40009d, length 85) ---
        db "[In-Memory Child] Executed anonymously from RAM via sys_memfd_create & sys_execveat!", 10
    elf_payload_len equ $ - elf_payload

section .bss
    memfd_val       resq 1
    child_status    resd 1
    num_buf         resb 32

section .text

; ------------------------------------------------------------------------------
; Helper: Print fixed-size string to STDOUT
;   Inputs : RDI = buffer pointer, RSI = byte length
;   Clobbers: RAX, RCX, RDX, RSI, RDI, R11 (RCX/R11 clobbered by syscall)
; ------------------------------------------------------------------------------
print_str:
    ; Rearrange SysV-like args (RDI, RSI) into Linux syscall ABI (RDI, RSI, RDX)
    mov rax, SYS_WRITE              ; RAX = 1 (sys_write syscall number)
    mov rdx, rsi                    ; RDX = count (arg3)
    mov rsi, rdi                    ; RSI = buf   (arg2, RIP-rel address from caller)
    mov rdi, STDOUT_FILENO          ; RDI = 1     (arg1 = STDOUT fd)
    syscall                         ; Ring-3 -> Ring-0; RCX=RIP, R11=RFLAGS; RAX=bytes written
    ret                             ; Pop return RIP from [RSP] and resume caller

; ------------------------------------------------------------------------------
; Helper: Print 64-bit unsigned integer in decimal followed by newline
;   Inputs : RDI = unsigned 64-bit integer
;   Dataflow: Converts backwards from num_buf+31 down toward num_buf[0]
; ------------------------------------------------------------------------------
print_u64:
    mov rax, rdi                    ; RAX = dividend (value to convert)
    lea rsi, [num_buf + 31]         ; RSI = RIP-relative ptr to last byte of 32B scratch buffer
    mov byte [rsi], 10              ; Store trailing '\n' (0x0A) at end of buffer
    mov r8, 10                      ; R8 = constant divisor 10 (64-bit)

.loop:
    dec rsi                         ; Step cursor backward 1 byte for next ASCII digit
    xor rdx, rdx                    ; Clear RDX so unsigned 128-bit dividend RDX:RAX = 0:RAX
    div r8                          ; Unsigned divide RDX:RAX / 10 -> RAX=quotient, RDX=remainder (0..9)
    add dl, '0'                     ; Convert remainder (0..9) in DL to ASCII ('0'..'9')
    mov [rsi], dl                   ; Write ASCII digit into [RSI]
    test rax, rax                   ; Set ZF=1 if quotient RAX == 0 (no more digits)
    jnz .loop                       ; Loop while quotient != 0 (macro-op fuses test+jnz on x86-64)

    ; Compute byte length = (num_buf + 32) - RSI, then invoke sys_write
    lea rdx, [num_buf + 32]         ; RDX = one past end of num_buf
    sub rdx, rsi                    ; RDX = total bytes (digits + '\n')
    mov rax, SYS_WRITE              ; RAX = 1 (sys_write)
    mov rdi, STDOUT_FILENO          ; RDI = 1 (STDOUT); RSI already points to first digit
    syscall                         ; Kernel writes [RSI .. RSI+RDX) to STDOUT
    ret

; ------------------------------------------------------------------------------
; Entry Point (_start)
;   `default rel` makes all [symbol] memory operands RIP-relative, and `mov reg, sym`
;   encodes 64-bit/32-bit absolute addresses where appropriate.
; ------------------------------------------------------------------------------
_start:
    ; 1. Print Banner
    mov rdi, banner                 ; RDI = address of banner string
    mov rsi, banner_len             ; RSI = byte length of banner
    call print_str                  ; Push return RIP and jump to print_str

    ; 2. Create anonymous in-memory file descriptor via sys_memfd_create (319)
    mov rdi, msg_create             ; RDI = status message pointer
    mov rsi, msg_create_len         ; RSI = status message length
    call print_str

    mov rax, SYS_MEMFD_CREATE       ; RAX = 319 (sys_memfd_create)
    mov rdi, memfd_name             ; RDI = "anon_elf" (visible in /proc/self/fd/)
    mov rsi, MFD_ALLOW_SEALING      ; RSI = 2 (enable F_ADD_SEALS on this memfd)
    syscall                         ; Ring-0 creates tmpfs file; RAX = fd (>=0) or -errno (<0)

    test rax, rax                   ; Update SF/ZF from RAX without modifying RAX
    js .err_memfd_exit              ; Jump if SF=1 (negative return => syscall error)
    mov [memfd_val], rax            ; Persist memfd descriptor in .bss (RIP-relative store)

    ; Print created FD number
    mov rdi, msg_created_fd
    mov rsi, msg_created_fd_len
    call print_str

    mov rdi, [memfd_val]            ; Load 64-bit fd from .bss into RDI
    call print_u64

    ; 3. Write handcrafted 242-byte ELF64 binary into the anonymous RAM fd
    mov rdi, msg_writing
    mov rsi, msg_writing_len
    call print_str

    mov rax, SYS_WRITE              ; RAX = 1 (sys_write)
    mov rdi, [memfd_val]            ; RDI = anonymous memfd
    mov rsi, elf_payload            ; RSI = pointer to 242B ELF64 image in .rodata
    mov rdx, elf_payload_len        ; RDX = 242 bytes
    syscall                         ; Kernel copies ELF bytes into RAM page cache; RAX = written

    ; Save bytes written into callee-saved R14 (survives print_str/print_u64)
    mov r14, rax                    ; R14 = byte count returned by sys_write
    test r14, r14                   ; Check SF for negative error code
    js .err_write_exit

    ; Print written bytes confirmation
    mov rdi, msg_written
    mov rsi, msg_written_len
    call print_str

    mov rdi, r14                    ; RDI = byte count saved in R14
    call print_u64

    ; 4. Seal memfd via sys_fcntl(fd, F_ADD_SEALS, seals) so payload is immutable
    mov rdi, msg_sealing
    mov rsi, msg_sealing_len
    call print_str

    mov rax, SYS_FCNTL              ; RAX = 72 (sys_fcntl)
    mov rdi, [memfd_val]            ; RDI = memfd
    mov rsi, F_ADD_SEALS            ; RSI = 1033 (F_ADD_SEALS command)
    mov rdx, (F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW) ; RDX = 0x0E (forbid write/resize)
    syscall                         ; Kernel locks inode seals; RAX = 0 on success

    test rax, rax
    js .err_fcntl_exit

    mov rdi, msg_sealed
    mov rsi, msg_sealed_len
    call print_str

    ; 5. Fork child process: kernel clones page tables (Copy-On-Write)
    mov rdi, msg_forking
    mov rsi, msg_forking_len
    call print_str

    mov rax, SYS_FORK               ; RAX = 57 (sys_fork)
    syscall                         ; Returns twice: parent gets RAX=child_pid, child gets RAX=0

    test rax, rax                   ; Set SF/ZF based on fork return value
    js .err_fork_exit               ; SF=1 => fork failed (-errno)
    jz .child_process               ; ZF=1 (RAX == 0) => we are in the child process

    ; --------------------------------------------------------------------------
    ; Parent Process Logic (RAX = child PID > 0)
    ; --------------------------------------------------------------------------
.parent_process:
    mov r12, rax                    ; Save child PID in callee-saved R12

    mov rdi, msg_parent_wait
    mov rsi, msg_parent_wait_len
    call print_str

    ; sys_wait4(pid, &wstatus, options=0, rusage=NULL)
    mov rax, SYS_WAIT4              ; RAX = 61 (sys_wait4)
    mov rdi, r12                    ; RDI = child PID to wait for
    mov rsi, child_status           ; RSI = &child_status (32-bit wait status in .bss)
    xor rdx, rdx                    ; RDX = 0 (blocking wait, no WNOHANG)
    xor r10, r10                    ; R10 = NULL (arg4 in syscall ABI is R10, not RCX)
    syscall                         ; Parent sleeps in kernel until child exits

    ; Extract exit status: WEXITSTATUS(status) = (status >> 8) & 0xff
    mov eax, [child_status]         ; Load 32-bit wstatus (zero-extends EAX -> RAX)
    shr eax, 8                      ; Shift bits [15:8] (exit code) down to [7:0]
    and eax, 0xff                   ; Mask to low 8 bits (0..255)
    mov r13d, eax                   ; Save exit code in R13D (zero-extends R13[63:32] = 0)

    mov rdi, msg_parent_success
    mov rsi, msg_parent_success_len
    call print_str

    mov edi, r13d                   ; 32-bit move zero-extends EDI -> RDI
    call print_u64

    ; Close anonymous memfd (parent's reference; kernel frees RAM once all refs close)
    mov rax, SYS_CLOSE              ; RAX = 3 (sys_close)
    mov rdi, [memfd_val]            ; RDI = memfd
    syscall

    ; Print final summary
    mov rdi, msg_summary
    mov rsi, msg_summary_len
    call print_str

    ; Exit parent with 0 if child exit code was 42, else 1
    cmp r13d, 42                    ; Compare child exit code against expected 42 (sets ZF)
    jne .err_exit                   ; ZF=0 => unexpected exit code

    mov rax, SYS_EXIT               ; RAX = 60 (sys_exit)
    xor rdi, rdi                    ; RDI = 0 (EXIT_SUCCESS; xor reg32,reg32 breaks deps)
    syscall                         ; Terminate parent process (does not return)

    ; --------------------------------------------------------------------------
    ; Child Process Logic (RAX == 0 after fork)
    ; --------------------------------------------------------------------------
.child_process:
    ; sys_execveat(dirfd, pathname, argv, envp, flags)
    ;   Kernel inspects memfd's ELF64 header, maps PT_LOAD at 0x400000,
    ;   replaces child's virtual address space, and sets RIP = 0x400078.
    mov rax, SYS_EXECVEAT           ; RAX = 322 (sys_execveat)
    mov rdi, [memfd_val]            ; arg1 (RDI) = dirfd (anonymous memfd)
    mov rsi, empty_path             ; arg2 (RSI) = "" (empty pathname)
    mov rdx, child_argv             ; arg3 (RDX) = argv array ["[anon_payload]", NULL]
    mov r10, child_envp             ; arg4 (R10) = envp array [NULL]
    mov r8, AT_EMPTY_PATH           ; arg5 (R8)  = 0x1000 (execute dirfd itself)
    syscall                         ; On success, never returns; child runs ELF @ 0x400078

    ; Fallback if sys_execveat failed and returned to userland
    mov rdi, err_execveat
    mov rsi, err_execveat_len
    call print_str

    mov rax, SYS_EXIT               ; RAX = 60
    mov rdi, 1                      ; RDI = 1 (failure exit code)
    syscall

    ; --------------------------------------------------------------------------
    ; Error Handlers
    ; --------------------------------------------------------------------------
.err_memfd_exit:
    mov rdi, err_memfd
    mov rsi, err_memfd_len
    call print_str
    jmp .err_exit

.err_write_exit:
    mov rdi, err_write
    mov rsi, err_write_len
    call print_str
    jmp .err_exit

.err_fcntl_exit:
    mov rdi, err_fcntl
    mov rsi, err_fcntl_len
    call print_str
    jmp .err_exit

.err_fork_exit:
    mov rdi, err_fork
    mov rsi, err_fork_len
    call print_str

.err_exit:
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall
