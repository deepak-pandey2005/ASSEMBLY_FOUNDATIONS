; ==============================================================================
; projects/01_interactive_snake_game/snake_opt.asm
; Optimized Terminal Snake: Single-Buffer ANSI Frame Flush (1 sys_write/frame)
; Eliminates ~900 per-cell sys_write syscalls per frame from snake_unopt.asm.
;
; ==============================================================================
; CPU EXECUTION VISUALIZATION (Single-Syscall Frame Buffer & Register Map)
; ==============================================================================
;
;  Register Allocation (Zero memory-loads for hot state inside .game_loop):
;    RBP = &snake_x[0]     RBX = &snake_y[0]     R12D = snake_len
;    R13D = dx             R14D = dy             R15D = food_x (y=10)
;    RDI = write cursor into frame_buf[0..4095]  R8D = row Y, R9D = col X
;
;  +-------------------------------------------------------------------------+
;  | 1. Build Entire Frame in L1-Cached RAM (frame_buf):                     |
;  |    [RDI] <- "\033[H" + hdr_line + top_border (REP STOSB)                |
;  |    For R8D = 0..19:                                                     |
;  |      For R9D = 0..39: check (R9D,R8D) vs food / snake[0..R12D-1]        |
;  |      [RDI++] = '@' | 'o' | '*' | ' '  (pure L1 store, 0 syscalls!)      |
;  |    [RDI] <- bot_border                                                  |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 2. Single Ring-3 -> Ring-0 Flush:                                       |
;  |    RDX = RDI - &frame_buf (~950 bytes)                                  |
;  |    SYSCALL sys_write(1, frame_buf, RDX)  <-- ONLY 1 write per frame!    |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 3. Poll stdin (sys_read, 1 byte) -> update R13D/R14D -> shift tail      |
;  |    -> advance head -> wrap bounds -> sys_nanosleep(80ms) -> loop        |
;  +-------------------------------------------------------------------------+
;
; ==============================================================================
%include "../../lib/io.inc"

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
    mov eax, SYS_IOCTL                  ; 32-bit write zero-extends RAX = 16 (sys_ioctl)
    xor edi, edi                        ; RDI = 0 (stdin fd); 32-bit XOR breaks dependency
    mov esi, TCGETS                     ; RSI = 0x5401 (TCGETS)
    lea rdx, [rel orig_t]               ; RDX = RIP-relative address of orig_t
    syscall                             ; Ring-3 -> Ring-0: read current termios

    lea rsi, [rel orig_t]               ; RSI = source termios
    lea rdi, [rel raw_t]                ; RDI = destination raw termios
    mov ecx, 64                         ; RCX = 64 bytes
    rep movsb                           ; Copy 64 bytes via ERMS microcode loop
    and dword [rel raw_t + 12], ~0x000A ; Clear ICANON (bit 1) | ECHO (bit 3) in c_lflag
    mov byte  [rel raw_t + 17 + 6], 0   ; VMIN = 0 (non-blocking read)
    mov byte  [rel raw_t + 17 + 5], 0   ; VTIME = 0 (no timeout)

    mov eax, SYS_IOCTL                  ; RAX = 16 (sys_ioctl)
    xor edi, edi                        ; RDI = 0 (stdin)
    mov esi, TCSETS                     ; RSI = 0x5402 (TCSETS)
    lea rdx, [rel raw_t]                ; RDX = modified termios
    syscall                             ; Apply raw mode

    WRITE_FD STDOUT, clear_seq, len_clear

    ; Init 4-segment snake at (10,10)..(7,10)
    lea rbp, [rel snake_x]              ; RBP = base pointer to snake_x[]
    lea rbx, [rel snake_y]              ; RBX = base pointer to snake_y[]
    mov r12d, 4                         ; R12D = snake_len = 4 (zero-extends R12)
    xor ecx, ecx                        ; ECX = index i = 0
.init_s:
    mov eax, 10                         ; EAX = 10
    sub eax, ecx                        ; EAX = 10 - i (updates RFLAGS)
    mov [rbp + rcx*4], eax              ; snake_x[i] = 10 - i (SIB addressing)
    mov dword [rbx + rcx*4], 10         ; snake_y[i] = 10
    inc ecx                             ; i++
    cmp ecx, r12d                       ; i < snake_len?
    jl .init_s

    mov r13d, 1                         ; R13D = dx = 1
    xor r14d, r14d                      ; R14D = dy = 0
    mov r15d, 20                        ; R15D = food_x = 20 (y=10)

.game_loop:
    ; 1. Build entire frame into frame_buf in RAM
    lea rdi, [rel frame_buf]            ; RDI = cursor at start of 4KB frame_buf
    mov word [rdi], 0x5B1B              ; Little-endian store: byte[0]=0x1B (ESC), byte[1]='['
    mov byte [rdi + 2], 'H'             ; Complete "\033[H" (cursor home)
    add rdi, 3                          ; Advance cursor by 3 bytes

    lea rsi, [rel hdr_line]             ; RSI = header text
    mov ecx, len_hdr                    ; RCX = header length
    rep movsb                           ; Append header into frame_buf

    ; Top border
    mov ecx, BOARD_W + 2                ; RCX = 42 '#' chars
    mov al, '#'                         ; AL = fill character
    rep stosb                           ; Write 42 '#' bytes in one burst
    mov byte [rdi], 10                  ; Append '\n'
    inc rdi

    ; 20 rows x 40 cols
    xor r8d, r8d                        ; R8D = row Y = 0
.row_l:
    cmp r8d, BOARD_H                    ; Y >= 20?
    jge .bot_border
    mov byte [rdi], '#'                 ; Left border wall
    inc rdi
    xor r9d, r9d                        ; R9D = col X = 0
.col_l:
    cmp r9d, BOARD_W                    ; X >= 40?
    jge .row_end

    mov al, ' '                         ; Default cell = empty space
    ; Check food at (r15d, 10)
    cmp r8d, 10                         ; Y == 10?
    jne .chk_snake
    cmp r9d, r15d                       ; X == food_x?
    jne .chk_snake
    mov al, '*'                         ; Food character
    jmp .put_cell

.chk_snake:
    xor ecx, ecx                        ; ECX = segment index 0..R12D-1
.s_lp:
    cmp ecx, r12d
    jge .put_cell
    cmp r9d, [rbp + rcx*4]              ; X == snake_x[ECX]?
    jne .s_nx
    cmp r8d, [rbx + rcx*4]              ; Y == snake_y[ECX]?
    jne .s_nx
    mov al, 'o'                         ; Body segment
    test ecx, ecx                       ; Sets ZF=1 if ECX == 0 (head)
    jnz .put_cell
    mov al, '@'                         ; Head segment
    jmp .put_cell
.s_nx:
    inc ecx
    jmp .s_lp

.put_cell:
    mov [rdi], al                       ; Store cell char to L1-cached frame_buf
    inc rdi
    inc r9d                             ; X++
    jmp .col_l

.row_end:
    mov byte [rdi], '#'                 ; Right border wall
    mov byte [rdi + 1], 10              ; Newline
    add rdi, 2
    inc r8d                             ; Y++
    jmp .row_l

.bot_border:
    mov ecx, BOARD_W + 2                ; 42 '#' chars
    mov al, '#'
    rep stosb
    mov byte [rdi], 10                  ; Final newline
    inc rdi

    ; Flush entire frame in ONE sys_write!
    lea rsi, [rel frame_buf]            ; RSI = buffer start
    mov rdx, rdi
    sub rdx, rsi                        ; RDX = total frame byte count (RDI - RSI)
    mov eax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov edi, STDOUT                     ; RDI = 1 (stdout fd)
    syscall                             ; Single Ring-3 -> Ring-0 transition per frame

    ; Non-blocking key read
    mov eax, SYS_READ                   ; RAX = 0 (sys_read)
    xor edi, edi                        ; RDI = 0 (stdin fd)
    lea rsi, [rel key_buf]              ; RSI = 1-byte key buffer
    mov edx, 1                          ; RDX = 1 byte
    syscall                             ; Returns RAX = 1 if key available, 0 otherwise
    cmp rax, 1
    jne .step_snake
    mov al, [rel key_buf]               ; AL = pressed key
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
.dir_u: xor r13d, r13d                  ; dx = 0
        mov r14d, -1                    ; dy = -1
        jmp .step_snake
.dir_d: xor r13d, r13d                  ; dx = 0
        mov r14d, 1                     ; dy = +1
        jmp .step_snake
.dir_l: mov r13d, -1                    ; dx = -1
        xor r14d, r14d                  ; dy = 0
        jmp .step_snake
.dir_r: mov r13d, 1                     ; dx = +1
        xor r14d, r14d                  ; dy = 0

.step_snake:
    mov ecx, r12d                       ; ECX = snake_len
    dec ecx                             ; ECX = len - 1
.shift:
    test ecx, ecx                       ; Sets SF/ZF for signed <= 0 check
    jle .upd_head
    mov eax, [rbp + rcx*4 - 4]          ; EAX = snake_x[ECX - 1]
    mov [rbp + rcx*4], eax              ; snake_x[ECX] = EAX
    mov eax, [rbx + rcx*4 - 4]          ; EAX = snake_y[ECX - 1]
    mov [rbx + rcx*4], eax              ; snake_y[ECX] = EAX
    dec ecx
    jmp .shift
.upd_head:
    add [rel snake_x], r13d             ; snake_x[0] += dx (RMW in memory)
    add [rel snake_y], r14d             ; snake_y[0] += dy

    ; Wrap bounds cleanly
    cmp dword [rel snake_x], 0          ; Signed compare: wrap < 0 to BOARD_W - 1
    jge .chk_rx
    mov dword [rel snake_x], BOARD_W - 1
.chk_rx:
    cmp dword [rel snake_x], BOARD_W    ; Wrap >= BOARD_W to 0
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
    mov eax, SYS_NANOSLEEP              ; RAX = 35 (sys_nanosleep)
    lea rdi, [rel frame_delay]          ; RDI = &{0, 80000000}
    xor esi, esi                        ; RSI = NULL
    syscall                             ; Sleep 80ms in kernel
    jmp .game_loop

.quit:
    mov eax, SYS_IOCTL                  ; RAX = 16 (sys_ioctl)
    xor edi, edi                        ; RDI = 0 (stdin)
    mov esi, TCSETS                     ; RSI = 0x5402
    lea rdx, [rel orig_t]               ; Restore original termios
    syscall
    WRITE_FD STDOUT, restore_seq, len_restore
    EXIT_CODE 0
