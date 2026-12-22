; ==============================================================================
; Program: ansi_canvas.asm
; Description: Terminal UI rendering with ANSI escape codes and colors
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
;
; static const char clear_screen[] = "\033[2J\033[H";
; static const char c_cyan[]       = "\033[1;36m";
; static const char c_green[]      = "\033[1;32m";
; static const char c_reset[]      = "\033[0m\n";
;
; static const char title_box[] =
;     "+================================================+\n"
;     "|   ASSEMBLY FOUNDATIONS TERMINAL CANVAS UI      |\n"
;     "+================================================+\n";
;
; static const char status_line[] =
;     "[+] Pure x86-64 Assembly Direct Terminal Control!\n"
;     "[+] Framebuffer rendering active. Zero dependencies.\n";
;
; int main(void) {
;     write(STDOUT_FILENO, clear_screen, sizeof(clear_screen) - 1);
;     write(STDOUT_FILENO, c_cyan, sizeof(c_cyan) - 1);
;     write(STDOUT_FILENO, title_box, sizeof(title_box) - 1);
;     write(STDOUT_FILENO, c_green, sizeof(c_green) - 1);
;     write(STDOUT_FILENO, status_line, sizeof(status_line) - 1);
;     write(STDOUT_FILENO, c_reset, sizeof(c_reset) - 1);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (ANSI Escape Sequence Stream via Ring-3 -> Ring-0 TTY):
; ------------------------------------------------------------------------------
;   User Space (Ring 3)              Kernel (Ring 0)         Terminal Emulator
;   +--------------------------+     +--------------+     +--------------------+
;   | 1. sys_write(clear_scr)  |---->|              |---->| ESC[2J (clear)     |
;   | 2. sys_write(c_cyan)     |---->|  PTY / TTY   |---->| ESC[H  (home 1,1)  |
;   | 3. sys_write(title_box)  |---->|  Write Queue |---->| SGR 1;36m (Cyan)   |
;   | 4. sys_write(c_green)    |---->|  (RAX=1,     |---->| Draws ASCII Box    |
;   | 5. sys_write(status_line)|---->|   RDI=1)     |---->| SGR 1;32m (Green)  |
;   | 6. sys_write(c_reset)    |---->|              |---->| SGR 0m (Reset)+\n  |
;   +--------------------------+     +--------------+     +--------------------+
;          |
;          v
;   [ sys_exit(0) ] (RAX=60, RDI=0) -> Process terminates cleanly
; ==============================================================================

section .data
    ; ANSI Escape Sequences (ESC = 0x1B = 27 decimal):
    ; \033[2J = Clear entire screen, \033[H = Move cursor to home (row 1, col 1)
    clear_screen: db 27, "[2J", 27, "[H"
    len_clear:    equ $ - clear_screen

    ; SGR (Select Graphic Rendition) color escape codes
    c_cyan:   db 27, "[1;36m"          ; Bold Cyan foreground
    len_cyan: equ $ - c_cyan

    c_green:  db 27, "[1;32m"          ; Bold Green foreground
    len_green:equ $ - c_green

    c_reset:  db 27, "[0m", 10          ; Reset all attributes + trailing newline
    len_reset:equ $ - c_reset

    ; UI Graphics
    title_box:
        db "+================================================+", 10
        db "|   ASSEMBLY FOUNDATIONS TERMINAL CANVAS UI      |", 10
        db "+================================================+", 10
    len_title: equ $ - title_box

    status_line:
        db "[+] Pure x86-64 Assembly Direct Terminal Control!", 10
        db "[+] Framebuffer rendering active. Zero dependencies.", 10
    len_status: equ $ - status_line

section .text
global _start

_start:
    ; 1. Clear screen and move cursor to (1, 1)
    ; C equivalent: write(1, clear_screen, len_clear);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [clear_screen]     ; RSI = ESC[2J ESC[H bytes
    mov rdx, len_clear          ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition (clobbers RCX, R11)

    ; 2. Set color to Cyan
    ; C equivalent: write(1, c_cyan, len_cyan);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [c_cyan]           ; RSI = ESC[1;36m
    mov rdx, len_cyan           ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; 3. Draw Title Box
    ; C equivalent: write(1, title_box, len_title);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [title_box]        ; RSI = box-drawing string
    mov rdx, len_title          ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; 4. Set color to Green
    ; C equivalent: write(1, c_green, len_green);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [c_green]          ; RSI = ESC[1;32m
    mov rdx, len_green          ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; 5. Print Status Messages
    ; C equivalent: write(1, status_line, len_status);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [status_line]      ; RSI = status text
    mov rdx, len_status         ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; 6. Reset Color and Output Final Newline
    ; C equivalent: write(1, c_reset, len_reset);
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [c_reset]          ; RSI = ESC[0m\n
    mov rdx, len_reset          ; RDX = byte count
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Exit cleanly
    ; C equivalent: _exit(0);
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit code 0)
    syscall                     ; Terminate process
