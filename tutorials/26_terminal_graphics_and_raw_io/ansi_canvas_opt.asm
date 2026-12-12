; ==============================================================================
; tutorials/26_terminal_graphics_and_raw_io/ansi_canvas_opt.asm
; Optimized Single-Syscall ANSI Terminal Canvas (batches entire frame in RAM)
; ==============================================================================
%include "../../projects/common/io_helpers.inc"

section .data
    hdr_seq: db 27, "[1;36m=== [OPT 1-SYSCALL ANSI CANVAS] ===", 27, "[0m", 10
    len_hdr: equ $ - hdr_seq

section .bss
    canvas_buf: resb 2048

section .text
global _start
_start:
    lea rdi, [rel canvas_buf]
    lea rsi, [rel hdr_seq]
    mov ecx, len_hdr
    rep movsb

    ; Build an 8x16 checkerboard into canvas_buf in RAM (zero syscalls in loop)
    xor r8d, r8d
.row:
    cmp r8d, 8
    jge .flush
    xor r9d, r9d
.col:
    cmp r9d, 16
    jge .eol
    mov eax, r8d
    xor eax, r9d
    and eax, 1
    mov dl, '#'
    mov bl, '.'
    test eax, eax
    cmovnz edx, ebx
    mov [rdi], dl
    inc rdi
    inc r9d
    jmp .col
.eol:
    mov byte [rdi], 10
    inc rdi
    inc r8d
    jmp .row

.flush:
    lea rsi, [rel canvas_buf]
    mov rdx, rdi
    sub rdx, rsi
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    EXIT_CODE 0
