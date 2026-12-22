; ==============================================================================
; Program: data_sections.asm
; Description: Demonstrates data transfer across .rodata, .data, and .bss
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — ELF Memory Segments & Data Transfer Flow:
;
;   +-------------------+     +-------------------+     +-------------------+
;   | .rodata (R--)     |     | .data (RW-)       |     | .bss (RW-, 0-fill)|
;   | greeting[]        |     | init_val (8B)     |     | buffer[64]        |
;   | (ELF file bytes)  |     | status_byte (1B)  |     | saved_val (8B)    |
;   +-------------------+     +-------------------+     +-------------------+
;            |                         |                         ^  ^
;            | sys_write(1, greeting)  | mov rax, [init_val]     |  |
;            v                         +---> RAX ---> [saved_val]+  |
;      [Kernel stdout]                 |                            |
;                                      | mov byte [buffer+i], 'A'/'B'/'\n'
;                                      +----------------------------+
;                                      |
;                                      v sys_write(1, buffer, 3) -> [Kernel stdout]
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <stdint.h>
;
; // .rodata section (Read-Only Data)
; static const char greeting[] = "Assembler initialized\n";
;
; // .data section (Initialized Read-Write Data)
; static uint64_t init_val = 0x1122334455667788ULL;
; static uint8_t  status_byte = 1;
;
; // .bss section (Uninitialized Zero-Filled RAM)
; static char     buffer[64];
; static uint64_t saved_val;
;
; int main(void) {
;     // 1. Write from .rodata
;     write(STDOUT_FILENO, greeting, sizeof(greeting) - 1);
;
;     // 2. Load from .data and save into .bss
;     saved_val = init_val;
;
;     // 3. Write bytes into .bss array
;     buffer[0] = 'A';
;     buffer[1] = 'B';
;     buffer[2] = '\n';
;
;     // 4. Write from .bss
;     write(STDOUT_FILENO, buffer, 3);
;
;     _exit(0);
; }
; ==============================================================================

section .rodata
    ; C equivalent: static const char greeting[] = "Assembler initialized\n";
    greeting: db "Assembler initialized", 10, 0
    greeting_len: equ $ - greeting

section .data
    ; C equivalent: static uint64_t init_val = 0x1122334455667788ULL;
    init_val: dq 0x1122334455667788
    ; C equivalent: static uint8_t status_byte = 1;
    status_byte: db 1

section .bss
    ; C equivalent: static char buffer[64]; (uninitialized, zeroed by kernel)
    buffer: resb 64
    ; C equivalent: static uint64_t saved_val;
    saved_val: resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Print greeting from .rodata
    ; C equivalent: write(1, greeting, greeting_len);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, greeting           ; RSI = &greeting[0] (virtual addr in .rodata, R-- page)
    mov rdx, greeting_len       ; RDX = byte count (23 bytes)
    syscall                     ; Ring-3 -> Ring-0: kernel copies .rodata bytes to stdout

    ; --------------------------------------------------------------------------
    ; 2. Load from .data into register, store into .bss
    ; C equivalent: saved_val = init_val;
    ; --------------------------------------------------------------------------
    mov rax, [init_val]         ; Load 64-bit QWORD from .data -> RAX (0x1122334455667788)
    mov [saved_val], rax        ; Store 64-bit QWORD from RAX -> .bss (demand-zeroed page)

    ; --------------------------------------------------------------------------
    ; 3. Store individual bytes into buffer array in .bss
    ; C equivalent: buffer[0] = 'A'; buffer[1] = 'B'; buffer[2] = '\n';
    ; --------------------------------------------------------------------------
    mov byte [buffer], 'A'      ; Store 8-bit imm 0x41 ('A') into .bss[buffer+0]
    mov byte [buffer + 1], 'B'  ; Store 8-bit imm 0x42 ('B') into .bss[buffer+1]
    mov byte [buffer + 2], 10   ; Store 8-bit imm 0x0A ('\n') into .bss[buffer+2]

    ; --------------------------------------------------------------------------
    ; 4. Print buffer from .bss
    ; C equivalent: write(1, buffer, 3);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, buffer             ; RSI = &buffer[0] (virtual addr in .bss, RW- page)
    mov rdx, 3                  ; RDX = 3 bytes ("AB\n")
    syscall                     ; Ring-3 -> Ring-0: kernel writes 3 bytes to stdout

    ; --------------------------------------------------------------------------
    ; 5. Clean exit
    ; C equivalent: _exit(0);
    ; --------------------------------------------------------------------------
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (dependency-breaking zero idiom, ZF=1)
    syscall                     ; Ring-3 -> Ring-0: kernel terminates process
