; ==============================================================================
; Program: user_input.asm
; Description: Read a line from stdin (keyboard) and echo it back to stdout
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Interactive STDIN/STDOUT Syscall Sequence:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [User Space .bss]         [Ring-3 -> Ring-0 Syscalls]      [Kernel TTY] │
;   │ prompt ("Please enter..") ──[1. sys_write(1, prompt, 24)]───> stdout    │
;   │ buffer[64]                <─[2. sys_read(0, buffer, 64)]──── stdin      │
;   │   └─> [bytes_read] <── RAX (actual bytes read incl. '\n')               │
;   │ greeting ("Hello, ")      ──[3. sys_write(1, greeting, 7)]──> stdout    │
;   │ buffer[0..bytes_read]     ──[4. sys_write(1, buffer, cnt)]──> stdout    │
;   │                           ──[5. sys_exit(0)]────────────────> exit(0)   │
;   └─────────────────────────────────────────────────────────────────────────┘
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
;
; static const char prompt[] = "Please enter your name: ";
; static const char greeting[] = "Hello, ";
; static char buffer[64];
; static ssize_t bytes_read;
;
; int main(void) {
;     // 1. Print prompt
;     write(STDOUT_FILENO, prompt, sizeof(prompt) - 1);
;
;     // 2. Read from stdin
;     bytes_read = read(STDIN_FILENO, buffer, sizeof(buffer));
;
;     // 3. Print greeting prefix
;     write(STDOUT_FILENO, greeting, sizeof(greeting) - 1);
;
;     // 4. Print user's name
;     if (bytes_read > 0) {
;         write(STDOUT_FILENO, buffer, bytes_read);
;     }
;
;     _exit(0);
; }
; ==============================================================================

section .data
    prompt: db "Please enter your name: "
    prompt_len: equ $ - prompt

    greeting: db "Hello, "
    greeting_len: equ $ - greeting

section .bss
    buffer: resb 64             ; reserve 64 bytes for input string
    bytes_read: resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Print prompt
    ; C equivalent: write(1, prompt, prompt_len);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, prompt             ; RSI = &prompt[0] (24 bytes in .data)
    mov rdx, prompt_len         ; RDX = byte count (24)
    syscall                     ; Ring-3 -> Ring-0: kernel writes prompt to stdout

    ; --------------------------------------------------------------------------
    ; 2. Read user input from stdin (fd: 0)
    ; C equivalent: bytes_read = read(0, buffer, 64);
    ; --------------------------------------------------------------------------
    mov rax, 0                  ; RAX = SYS_read (0)
    mov rdi, 0                  ; RDI = STDIN_FILENO (0)
    mov rsi, buffer             ; RSI = &buffer[0] (64B .bss buffer)
    mov rdx, 64                 ; RDX = max byte count (64)
    syscall                     ; Ring-3 -> Ring-0: blocks until '\n' or EOF; RAX = bytes read
    ; RAX contains number of bytes actually read (including '\n')
    mov [bytes_read], rax       ; Save actual byte count -> .bss[bytes_read]

    ; --------------------------------------------------------------------------
    ; 3. Print greeting prefix ("Hello, ")
    ; C equivalent: write(1, greeting, greeting_len);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, greeting           ; RSI = &greeting[0] ("Hello, ")
    mov rdx, greeting_len       ; RDX = 7 bytes
    syscall                     ; Ring-3 -> Ring-0: writes "Hello, " to stdout

    ; --------------------------------------------------------------------------
    ; 4. Print user's name from buffer
    ; C equivalent: write(1, buffer, bytes_read);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, buffer             ; RSI = &buffer[0] (user input bytes)
    mov rdx, [bytes_read]       ; RDX = actual bytes read (loaded from .bss)
    syscall                     ; Ring-3 -> Ring-0: echoes user input to stdout

    ; --------------------------------------------------------------------------
    ; 5. Clean exit
    ; C equivalent: _exit(0);
    ; --------------------------------------------------------------------------
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (dependency-breaking zero idiom)
    syscall                     ; Ring-3 -> Ring-0 trap: _exit(0)
