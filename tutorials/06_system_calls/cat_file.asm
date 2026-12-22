; ==============================================================================
; Program: cat_file.asm
; Description: Open a file on disk, read its contents, and write them to stdout
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Multi-Syscall Ring-3 <-> Ring-0 File I/O Pipeline:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [Ring 3: User Space]                   [Ring 0: Linux Kernel VFS/Cache] │
;   │ 1. RAX=2 (open), RDI=&filename, RSI=0 ──> syscall ──> sys_open()        │
;   │    RAX < 0 (-errno) ? jl .open_error  <── RAX = fd (or -ENOENT)         │
;   │ 2. RAX=0 (read), RDI=fd, RSI=&buf     ──> syscall ──> sys_read(fd,buf)  │
;   │    R12 <── RAX (bytes_read; R12 is callee-saved, survives syscalls!)    │
;   │ 3. RAX=1 (write), RDI=1, RDX=R12      ──> syscall ──> sys_write(1,buf)  │
;   │ 4. RAX=3 (close), RDI=fd              ──> syscall ──> sys_close(fd)     │
;   │ 5. RAX=60 (exit), RDI=0               ──> syscall ──> do_exit(0)        │
;   └─────────────────────────────────────────────────────────────────────────┘
;   Note: Kernel preserves RBX, RBP, R12-R15 across `syscall`, but clobbers RCX/R11.
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <fcntl.h>
; #include <unistd.h>
; #include <stdlib.h>
;
; int main(void) {
;     const char filename[] = "sample.txt";
;     char buffer[512];
;
;     // 1. Open file
;     int fd = open(filename, O_RDONLY);
;     if (fd < 0) {
;         write(STDERR_FILENO, "Error opening file!\n", 20);
;         _exit(1);
;     }
;
;     // 2. Read from file
;     ssize_t bytes_read = read(fd, buffer, sizeof(buffer));
;
;     // 3. Write to stdout
;     if (bytes_read > 0) {
;         write(STDOUT_FILENO, buffer, bytes_read);
;     }
;
;     // 4. Close file
;     close(fd);
;
;     _exit(0);
; }
; ==============================================================================

section .data
    filename: db "sample.txt", 0        ; Null-terminated string for open()
    err_msg:  db "Error opening file!", 10
    err_len:  equ $ - err_msg

section .bss
    fd:     resq 1                      ; File descriptor returned by kernel
    buffer: resb 512                    ; Read buffer

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. OPEN FILE
    ; C equivalent: int fd = open("sample.txt", O_RDONLY, 0);
    ; --------------------------------------------------------------------------
    mov rax, 2                          ; RAX = SYS_open (2)
    mov rdi, filename                   ; RDI = &"sample.txt" (const char *pathname)
    mov rsi, 0                          ; RSI = O_RDONLY (0)
    mov rdx, 0                          ; RDX = mode (0, unused for O_RDONLY)
    syscall                             ; Ring-3 -> Ring-0: RIP->RCX, RFLAGS->R11; returns fd or -errno in RAX

    ; In Linux syscalls, negative return value (-1..-4095) indicates -errno
    ; C equivalent: if (fd < 0) goto open_error;
    cmp rax, 0                          ; Virtual sub (RAX - 0): sets SF=1 if RAX < 0
    jl  .open_error                     ; Signed < 0 (SF != OF): branch to error handler

    mov [fd], rax                       ; Store valid fd -> .bss[fd]

    ; --------------------------------------------------------------------------
    ; 2. READ FILE
    ; C equivalent: ssize_t bytes_read = read(fd, buffer, 512);
    ; --------------------------------------------------------------------------
    mov rax, 0                          ; RAX = SYS_read (0)
    mov rdi, [fd]                       ; RDI = int fd (loaded from .bss)
    mov rsi, buffer                     ; RSI = &buffer[0] (512B .bss destination)
    mov rdx, 512                        ; RDX = size_t count (max bytes to read)
    syscall                             ; Ring-3 -> Ring-0: kernel copies page-cache bytes -> buffer

    mov r12, rax                        ; Save bytes_read in R12 (preserved across syscalls)

    ; --------------------------------------------------------------------------
    ; 3. WRITE TO STDOUT
    ; C equivalent: write(STDOUT_FILENO, buffer, bytes_read);
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; RAX = SYS_write (1)
    mov rdi, 1                          ; RDI = STDOUT_FILENO (1)
    mov rsi, buffer                     ; RSI = &buffer[0]
    mov rdx, r12                        ; RDX = bytes_read (saved in R12)
    syscall                             ; Ring-3 -> Ring-0: kernel writes R12 bytes to fd 1

    ; --------------------------------------------------------------------------
    ; 4. CLOSE FILE
    ; C equivalent: close(fd);
    ; --------------------------------------------------------------------------
    mov rax, 3                          ; RAX = SYS_close (3)
    mov rdi, [fd]                       ; RDI = int fd
    syscall                             ; Ring-3 -> Ring-0: kernel releases file descriptor

    ; Clean exit
    ; C equivalent: _exit(0);
    mov rax, 60                         ; RAX = SYS_exit (60)
    xor rdi, rdi                        ; RDI = 0 (dependency-breaking zero idiom)
    syscall                             ; Ring-3 -> Ring-0: _exit(0)

.open_error:
    ; --------------------------------------------------------------------------
    ; Error Handler
    ; C equivalent: write(2, err_msg, err_len); _exit(1);
    ; --------------------------------------------------------------------------
    mov rax, 1                          ; RAX = SYS_write (1)
    mov rdi, 2                          ; RDI = STDERR_FILENO (2)
    mov rsi, err_msg                    ; RSI = &err_msg[0]
    mov rdx, err_len                    ; RDX = 20 bytes
    syscall                             ; Ring-3 -> Ring-0: print error to stderr

    mov rax, 60                         ; RAX = SYS_exit (60)
    mov rdi, 1                          ; RDI = 1 (non-zero failure exit code)
    syscall                             ; Ring-3 -> Ring-0: _exit(1)
