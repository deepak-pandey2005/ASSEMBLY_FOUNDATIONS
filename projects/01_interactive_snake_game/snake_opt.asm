; ==============================================================================
; projects/01_interactive_snake_game/snake_opt.asm
; Optimized Terminal Snake: Single-Buffer ANSI Frame Flush (1 sys_write/frame)
; Eliminates ~900 per-cell sys_write syscalls per frame from snake_unopt.asm.
; ==============================================================================
%include "../common/io_helpers.inc"

%define SYS_IOCTL     16
%define SYS_NANOSLEEP 35
%define TCGETS        0x5401
%define TCSETS        0x5402
%define BOARD_W       40
%define BOARD_H       20

section .data
    clear_seq:   db 27, "[2J", 27, "[H", 27, "[?25l"
    len_clear:   equ $ - clear_seq
    restore_seq: db 27, "[?25h", 27, "[0m", 10
    len_restore: equ $ - restore_seq
    home_seq:    db 27, "[H"
    hdr_line:    db "=== ASSEMBLY SNAKE [OPT 1-SYSCALL/FRAME] ===", 10
    len_hdr:     equ $ - hdr_line

    align 8
    frame_delay: dq 0, 80000000         ; 80 ms

section .bss
    orig_t:     resb 64
    raw_t:      resb 64
    snake_x:    resd 400
    snake_y:    resd 400
    frame_buf:  resb 4096               ; single contiguous frame buffer
    key_buf:    resb 4

section .text
global _start

_start:
    ; Enter raw non-canonical non-blocking termios mode
    mov eax, SYS_IOCTL
    xor edi, edi
    mov esi, TCGETS
    lea rdx, [rel orig_t]
    syscall

    lea rsi, [rel orig_t]
    lea rdi, [rel raw_t]
    mov ecx, 64
    rep movsb
    and dword [rel raw_t + 12], ~0x000A ; clear ICANON | ECHO
    mov byte  [rel raw_t + 17 + 6], 0   ; VMIN = 0
    mov byte  [rel raw_t + 17 + 5], 0   ; VTIME = 0

    mov eax, SYS_IOCTL
    xor edi, edi
    mov esi, TCSETS
    lea rdx, [rel raw_t]
    syscall

    WRITE_FD STDOUT, clear_seq, len_clear

    ; Init 4-segment snake at (10,10)..(7,10)
    lea rbp, [rel snake_x]
    lea rbx, [rel snake_y]
    mov r12d, 4                         ; snake_len
    xor ecx, ecx
.init_s:
    mov eax, 10
    sub eax, ecx
    mov [rbp + rcx*4], eax
    mov dword [rbx + rcx*4], 10
    inc ecx
    cmp ecx, r12d
    jl .init_s

    mov r13d, 1                         ; dx = 1
    xor r14d, r14d                      ; dy = 0
    mov r15d, 20                        ; food_x (y=10)

.game_loop:
    ; 1. Build entire frame into frame_buf in RAM
    lea rdi, [rel frame_buf]
    mov word [rdi], 0x5B1B              ; "\033["
    mov byte [rdi + 2], 'H'
    add rdi, 3

    lea rsi, [rel hdr_line]
    mov ecx, len_hdr
    rep movsb

    ; Top border
    mov ecx, BOARD_W + 2
    mov al, '#'
    rep stosb
    mov byte [rdi], 10
    inc rdi

    ; 20 rows x 40 cols
    xor r8d, r8d                        ; y
.row_l:
    cmp r8d, BOARD_H
    jge .bot_border
    mov byte [rdi], '#'
    inc rdi
    xor r9d, r9d                        ; x
.col_l:
    cmp r9d, BOARD_W
    jge .row_end

    mov al, ' '
    ; Check food at (r15d, 10)
    cmp r8d, 10
    jne .chk_snake
    cmp r9d, r15d
    jne .chk_snake
    mov al, '*'
    jmp .put_cell

.chk_snake:
    xor ecx, ecx
.s_lp:
    cmp ecx, r12d
    jge .put_cell
    cmp r9d, [rbp + rcx*4]
    jne .s_nx
    cmp r8d, [rbx + rcx*4]
    jne .s_nx
    mov al, 'o'
    test ecx, ecx
    jnz .put_cell
    mov al, '@'
    jmp .put_cell
.s_nx:
    inc ecx
    jmp .s_lp

.put_cell:
    mov [rdi], al
    inc rdi
    inc r9d
    jmp .col_l

.row_end:
    mov byte [rdi], '#'
    mov byte [rdi + 1], 10
    add rdi, 2
    inc r8d
    jmp .row_l

.bot_border:
    mov ecx, BOARD_W + 2
    mov al, '#'
    rep stosb
    mov byte [rdi], 10
    inc rdi

    ; Flush entire frame in ONE sys_write!
    lea rsi, [rel frame_buf]
    mov rdx, rdi
    sub rdx, rsi
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall

    ; Non-blocking key read
    mov eax, SYS_READ
    xor edi, edi
    lea rsi, [rel key_buf]
    mov edx, 1
    syscall
    cmp rax, 1
    jne .step_snake
    mov al, [rel key_buf]
    cmp al, 'q'
    je .quit
    cmp al, 'Q'
    je .quit
    cmp al, 'w'
    je .dir_u
    cmp al, 's'
    je .dir_d
    cmp al, 'a'
    je .dir_l
    cmp al, 'd'
    je .dir_r
    jmp .step_snake
.dir_u: xor r13d, r13d
        mov r14d, -1
        jmp .step_snake
.dir_d: xor r13d, r13d
        mov r14d, 1
        jmp .step_snake
.dir_l: mov r13d, -1
        xor r14d, r14d
        jmp .step_snake
.dir_r: mov r13d, 1
        xor r14d, r14d

.step_snake:
    mov ecx, r12d
    dec ecx
.shift:
    test ecx, ecx
    jle .upd_head
    mov eax, [rbp + rcx*4 - 4]
    mov [rbp + rcx*4], eax
    mov eax, [rbx + rcx*4 - 4]
    mov [rbx + rcx*4], eax
    dec ecx
    jmp .shift
.upd_head:
    add [rel snake_x], r13d
    add [rel snake_y], r14d

    ; Wrap bounds cleanly
    cmp dword [rel snake_x], 0
    jge .chk_rx
    mov dword [rel snake_x], BOARD_W - 1
.chk_rx:
    cmp dword [rel snake_x], BOARD_W
    jl .chk_uy
    mov dword [rel snake_x], 0
.chk_uy:
    cmp dword [rel snake_y], 0
    jge .chk_dy
    mov dword [rel snake_y], BOARD_H - 1
.chk_dy:
    cmp dword [rel snake_y], BOARD_H
    jl .sleep_frame
    mov dword [rel snake_y], 0

.sleep_frame:
    mov eax, SYS_NANOSLEEP
    lea rdi, [rel frame_delay]
    xor esi, esi
    syscall
    jmp .game_loop

.quit:
    mov eax, SYS_IOCTL
    xor edi, edi
    mov esi, TCSETS
    lea rdx, [rel orig_t]
    syscall
    WRITE_FD STDOUT, restore_seq, len_restore
    EXIT_CODE 0
