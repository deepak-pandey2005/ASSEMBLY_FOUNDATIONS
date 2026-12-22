; ==============================================================================
; Project: snake_unopt.asm
; Description: Fully playable terminal Snake game in pure x86-64 Linux assembly
; Assembler: NASM (Intel syntax)
; Linker: GNU ld (no libc)
;
; ==============================================================================
; CPU EXECUTION VISUALIZATION (x86-64 Ring-3 <-> Ring-0 Game Loop & Dataflow)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | _start: Init snake_x[0..3]/snake_y[0..3] in .bss, then enter raw mode  |
;  |   SYS_IOCTL (RAX=16, RDI=0, RSI=TCGETS/TCSETS, RDX=&termios)            |
;  |   Ring-3 -> Ring-0 (SYSCALL saves RIP->RCX, RFLAGS->R11) -> kernel tty  |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== MAIN GAME LOOP (.game_loop) ========================+
;  |                                                                         |
;  |  1. render_board:                                                       |
;  |     R12D = row Y (0..19), R13D = col X (0..39), RDI -> row_buf[0..42]   |
;  |     For each cell (R13D, R12D):                                         |
;  |       cmp snake_x[0]/y[0] -> '@' | cmp snake_x[EBX]/y[EBX] -> 'o'       |
;  |       cmp food_x/y        -> '*' | else -> ' '                          |
;  |     Row complete -> print_str -> SYS_WRITE(1, row_buf, 43)              |
;  |                                                                         |
;  |  2. process_input (Non-blocking: VMIN=0, VTIME=0):                      |
;  |     SYS_READ(0, &key_buf, 1) -> RAX = bytes read (0 or 1)               |
;  |     AL = key_buf[0] -> W/A/S/D updates [dir_x]/[dir_y] (blocks 180 deg) |
;  |                                                                         |
;  |  3. update_game:                                                        |
;  |     Tail shift: ECX = len-1 down to 1:                                  |
;  |       snake_x[ECX] = snake_x[ECX-1]  (SIB addressing: [base + RCX*4])   |
;  |     Head move:  snake_x[0] += dir_x, snake_y[0] += dir_y                |
;  |     Collisions: wall (0..39, 0..19) | self (RCX=1..len-1) -> game_over=1|
;  |     Food eaten: snake_len++, score+=10, LCG mod via unsigned DIV EBX    |
;  |                                                                         |
;  |  4. SYS_NANOSLEEP (RAX=35, RDI=&frame_delay [0s, 80ms], RSI=0)          |
;  |     Kernel suspends task in Ring-0 for 80,000,000 ns -> resumes loop    |
;  +=========================================================================+
;                                      | (game_over != 0)
;                                      v
;  +-------------------------------------------------------------------------+
;  | .end_game: restore_terminal (TCSETS orig_termios) -> show cursor        |
;  |            print msg_gameover -> SYS_EXIT (RAX=60, RDI=0)               |
;  +-------------------------------------------------------------------------+
;
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <termios.h>
; #include <unistd.h>
; #include <time.h>
; #include <stdlib.h>
; #include <stdbool.h>
;
; #define BOARD_W 40
; #define BOARD_H 20
;
; typedef struct { int x, y; } Point;
; static Point snake[400];
; static int snake_len = 4;
; static int dir_x = 1, dir_y = 0;
; static Point food = { 20, 10 };
; static int score = 0;
; static bool game_over = false;
;
; int main(void) {
;     // 1. Enter terminal raw mode (disable canonical buffer and echo)
;     struct termios orig_t, raw_t;
;     tcgetattr(0, &orig_t);
;     raw_t = orig_t;
;     raw_t.c_lflag &= ~(ICANON | ECHO);
;     tcsetattr(0, TCSANOW, &raw_t);
;
;     // 2. Hide cursor and clear terminal
;     write(1, "\033[2J\033[H\033[?25l", 14);
;
;     // Initialize snake body
;     for (int i = 0; i < snake_len; i++) {
;         snake[i].x = 10 - i; snake[i].y = 10;
;     }
;
;     struct timespec frame_delay = { .tv_sec = 0, .tv_nsec = 80000000 }; // 80ms
;
;     while (!game_over) {
;         // 3. Render board, snake, and food via ANSI escapes
;         // 4. Non-blocking input read (W/A/S/D/Q)
;         // 5. Shift snake segments: snake[i] = snake[i-1]
;         // 6. Update head: snake[0].x += dir_x; snake[0].y += dir_y;
;         // 7. Check collisions (walls: 0..BOARD_W, 0..BOARD_H; self-collision)
;         // 8. Check food eaten: score += 10, snake_len++, spawn_new_food()
;         nanosleep(&frame_delay, NULL);
;     }
;
;     // Restore terminal settings and exit
;     tcsetattr(0, TCSANOW, &orig_t);
;     write(1, "\033[?25h\033[0m\n", 9);
;     _exit(0);
; }
; ==============================================================================

section .data
    ; ANSI Codes
    clear_screen: db 27, "[2J", 27, "[H", 27, "[?25l" ; clear + hide cursor
    len_clear:    equ $ - clear_screen

    show_cursor:  db 27, "[?25h", 27, "[0m", 10
    len_show_cur: equ $ - show_cursor

    c_border:     db 27, "[1;34m"                       ; Blue
    len_c_border: equ $ - c_border

    c_snake:      db 27, "[1;32m"                       ; Green
    len_c_snake:  equ $ - c_snake

    c_food:       db 27, "[1;31m"                       ; Red
    len_c_food:   equ $ - c_food

    c_reset:      db 27, "[0m"
    len_c_reset:  equ $ - c_reset

    msg_title:    db "=== ASSEMBLY SNAKE === [W/A/S/D to move, Q to quit]", 10
    len_title:    equ $ - msg_title

    msg_gameover: db 27, "[12;15H", 27, "[1;31m*** GAME OVER! *** Final Score: "
    len_gameover: equ $ - msg_gameover

    ; Board settings (20 rows x 40 cols)
    BOARD_W       equ 40
    BOARD_H       equ 20

    ; Initial state
    dir_x:        dd 1                                  ; Moving right (+1, 0)
    dir_y:        dd 0
    snake_len:    dd 4
    score:        dd 0
    game_over:    db 0

    ; Delay between frames: 80 ms (80,000,000 ns)
    align 8
    frame_delay:
        dq 0                                            ; tv_sec
        dq 80000000                                     ; tv_nsec (80 ms)

section .bss
    ; termios structures (60 bytes each on Linux x86_64)
    orig_termios: resb 64
    raw_termios:  resb 64

    key_buf:      resb 4
    score_str:    resb 16

    ; Snake segment coordinate arrays (max 400 segments)
    snake_x:      resd 400
    snake_y:      resd 400

    food_x:       resd 1
    food_y:       resd 1

    ; Screen frame buffer for line drawing (row of 42 chars + newline)
    row_buf:      resb 48

section .text
global _start

; ------------------------------------------------------------------------------
; Helper: Print string
; RDI = string, RSI = length
; CPU: Saves caller's RAX/RDI/RSI/RDX on stack (RSP -= 32), invokes sys_write
;      (Ring-3 -> Ring-0 via SYSCALL; clobbers RCX and R11 internally), restores.
; ------------------------------------------------------------------------------
print_str:
    push rax                    ; Save RAX on stack (RSP -= 8)
    push rdi                    ; Save RDI (string pointer)
    push rsi                    ; Save RSI (string length)
    push rdx                    ; Save RDX
    mov rax, 1                  ; RAX = 1 (Linux x86-64 sys_write syscall number)
    mov rdx, rsi                ; RDX = arg3 (count = length)
    mov rsi, rdi                ; RSI = arg2 (buf = string pointer)
    mov rdi, 1                  ; RDI = arg1 (fd = 1, stdout)
    syscall                     ; Ring-3 -> Ring-0: kernel writes [RSI..RSI+RDX) to fd 1; RAX = bytes written
    pop rdx                     ; Restore RDX (RSP += 8)
    pop rsi                     ; Restore RSI
    pop rdi                     ; Restore RDI
    pop rax                     ; Restore RAX
    ret                         ; Pop return RIP from [RSP] and jump back

; ------------------------------------------------------------------------------
; Terminal: Set Raw Non-Blocking Mode
; CPU: Uses sys_ioctl (16) to read/modify struct termios in .bss, and REP MOVSB
;      (ERMS microcode loop) to copy 60 bytes from orig_termios to raw_termios.
; ------------------------------------------------------------------------------
set_raw_terminal:
    ; Get current termios: sys_ioctl(0, TCGETS(0x5401), orig_termios)
    mov rax, 16                 ; RAX = 16 (sys_ioctl)
    mov rdi, 0                  ; RDI = 0 (stdin fd)
    mov rsi, 0x5401             ; RSI = TCGETS ioctl request code
    lea rdx, [orig_termios]     ; RDX = effective address of 64-byte buffer in .bss
    syscall                     ; Kernel fills orig_termios with current tty attributes

    ; Copy orig to raw
    cld                         ; Clear Direction Flag (RFLAGS.DF=0) so REP MOVSB increments RSI/RDI
    lea rsi, [orig_termios]     ; RSI = source pointer
    lea rdi, [raw_termios]      ; RDI = destination pointer
    mov rcx, 60                 ; RCX = byte count (sizeof(struct termios) = 60 bytes)
    rep movsb                   ; Copy 60 bytes: [RDI++] = [RSI++], RCX-- until RCX == 0

    ; Disable ICANON (bit 1) and ECHO (bit 3) in c_lflag (offset 12)
    ; Read-modify-write 32-bit dword in RAM; updates RFLAGS (ZF/SF/PF)
    and dword [raw_termios + 12], ~(0x00000002 | 0x00000008)

    ; Set non-blocking read: VMIN=0 (offset 22), VTIME=0 (offset 23)
    mov byte [raw_termios + 22], 0 ; VMIN = 0 (sys_read returns immediately even if 0 bytes)
    mov byte [raw_termios + 23], 0 ; VTIME = 0 (no inter-character timeout)

    ; Apply raw termios: sys_ioctl(0, TCSETS(0x5402), raw_termios)
    mov rax, 16                 ; RAX = 16 (sys_ioctl)
    mov rdi, 0                  ; RDI = 0 (stdin fd)
    mov rsi, 0x5402             ; RSI = TCSETS (apply immediately)
    lea rdx, [raw_termios]      ; RDX = pointer to modified termios struct
    syscall                     ; Ring-3 -> Ring-0: kernel updates tty driver state
    ret

; ------------------------------------------------------------------------------
; Terminal: Restore Original Mode
; ------------------------------------------------------------------------------
restore_terminal:
    mov rax, 16                 ; RAX = 16 (sys_ioctl)
    mov rdi, 0                  ; RDI = 0 (stdin fd)
    mov rsi, 0x5402             ; RSI = TCSETS
    lea rdx, [orig_termios]     ; RDX = pointer to saved original termios
    syscall                     ; Kernel restores canonical + echo tty mode

    ; Show cursor and reset colors
    lea rdi, [show_cursor]      ; RDI = ANSI "\033[?25h\033[0m\n"
    mov rsi, len_show_cur       ; RSI = byte length
    call print_str              ; Flush escape sequence to stdout
    ret

; ------------------------------------------------------------------------------
; Game: Render the Board and Objects
; CPU: Nested loop R12D (Y: 0..19) x R13D (X: 0..39) builds each row in row_buf
;      via RDI pointer, then flushes 1 row per sys_write (22 syscalls/frame).
; ------------------------------------------------------------------------------
render_board:
    ; Move cursor home
    lea rdi, [clear_screen]     ; RDI = "\033[2J\033[H\033[?25l"
    mov rsi, len_clear          ; RSI = 13 bytes
    call print_str

    ; Print title
    lea rdi, [msg_title]
    mov rsi, len_title
    call print_str

    ; Draw Top Border (Blue)
    lea rdi, [c_border]
    mov rsi, len_c_border
    call print_str

    mov byte [row_buf], '#'     ; Left corner '#'
    mov rcx, BOARD_W            ; RCX = 40 columns
    lea rdi, [row_buf + 1]      ; RDI = destination write cursor
    mov al, '#'                 ; AL = fill byte
    rep stosb                   ; Fill 40 bytes: [RDI++] = AL, RCX-- until 0
    mov byte [rdi], '#'         ; Right corner '#'
    mov byte [rdi + 1], 10      ; '\n'
    mov byte [rdi + 2], 0       ; NUL terminator
    lea rdi, [row_buf]
    mov rsi, BOARD_W + 3        ; Length = 43 bytes ('#' + 40 '#' + '#' + '\n')
    call print_str

    ; Draw Grid Rows Y = 0 .. BOARD_H-1
    xor r12d, r12d              ; 32-bit XOR zeroes upper 32 bits of R12 (Y = 0)

.row_loop:
    cmp r12d, BOARD_H           ; RFLAGS = R12D - 20
    jge .board_bottom           ; Exit loop when Y >= 20

    lea rdi, [row_buf]          ; Reset RDI write cursor to start of row_buf
    mov byte [rdi], '#'         ; Left wall
    inc rdi                     ; Advance cursor past left wall

    xor r13d, r13d              ; Zero-extends R13 (col X = 0)
.col_loop:
    cmp r13d, BOARD_W           ; RFLAGS = R13D - 40
    jge .row_end                ; End of row when X >= 40

    ; Check if (r13d, r12d) is Snake Head
    cmp r13d, [snake_x]         ; Compare X with snake_x[0] (updates RFLAGS.ZF)
    jne .check_body
    cmp r12d, [snake_y]         ; Compare Y with snake_y[0]
    jne .check_body
    mov byte [rdi], '@'         ; Snake head
    jmp .next_col

.check_body:
    ; Check if in snake segments 1..snake_len-1
    mov ebx, 1                  ; EBX = segment index (zero-extends RBX = 1)
.body_check_loop:
    cmp ebx, [snake_len]        ; Compare index against active snake length
    jge .check_food
    cmp r13d, [snake_x + rbx*4] ; SIB addressing: base + RBX*4 (32-bit int array)
    jne .next_seg
    cmp r12d, [snake_y + rbx*4]
    jne .next_seg
    mov byte [rdi], 'o'         ; Snake body
    jmp .next_col
.next_seg:
    inc ebx                     ; Next segment (updates RFLAGS; RBX upper 32 bits stay 0)
    jmp .body_check_loop

.check_food:
    ; Check if Food
    cmp r13d, [food_x]
    jne .empty_cell
    cmp r12d, [food_y]
    jne .empty_cell
    mov byte [rdi], '*'         ; Food item
    jmp .next_col

.empty_cell:
    mov byte [rdi], ' '         ; Empty space

.next_col:
    inc rdi                     ; Advance row_buf write pointer
    inc r13d                    ; X++
    jmp .col_loop

.row_end:
    mov byte [rdi], '#'         ; Right wall
    mov byte [rdi + 1], 10      ; Newline
    inc rdi
    inc rdi                     ; RDI now points 1 byte past '\n'
    lea rsi, [row_buf]          ; RSI = row start
    mov rdx, rdi
    sub rdx, rsi                ; RDX = RDI - RSI (exact byte length = 43)
    mov rdi, rsi                ; RDI = buffer ptr for print_str
    mov rsi, rdx                ; RSI = length for print_str
    call print_str

    inc r12d                    ; Y++
    jmp .row_loop

.board_bottom:
    ; Draw Bottom Border
    mov byte [row_buf], '#'
    mov rcx, BOARD_W
    lea rdi, [row_buf + 1]
    mov al, '#'
    rep stosb
    mov byte [rdi], '#'
    mov byte [rdi + 1], 10
    mov byte [rdi + 2], 0
    lea rdi, [row_buf]
    mov rsi, BOARD_W + 3
    call print_str

    ; Reset color
    lea rdi, [c_reset]
    mov rsi, len_c_reset
    call print_str
    ret

; ------------------------------------------------------------------------------
; Read Keyboard Input (Non-blocking)
; CPU: sys_read(0, &key_buf, 1) returns RAX=1 if key pressed, 0 if empty.
; ------------------------------------------------------------------------------
process_input:
    mov rax, 0                  ; RAX = 0 (Linux sys_read)
    mov rdi, 0                  ; RDI = 0 (stdin fd)
    lea rsi, [key_buf]          ; RSI = 1-byte destination in .bss
    mov rdx, 1                  ; RDX = 1 byte max
    syscall                     ; Ring-3 -> Ring-0: non-blocking read (VMIN=0, VTIME=0)

    cmp rax, 1                  ; Did kernel return 1 byte? (updates RFLAGS.ZF)
    jne .no_input               ; If RAX == 0 (or < 0), no key was pressed

    mov al, [key_buf]           ; Load pressed ASCII byte into AL (lower 8 bits of RAX)
    ; Case insensitive handling
    cmp al, 'w'
    je .move_up
    cmp al, 'W'
    je .move_up

    cmp al, 's'
    je .move_down
    cmp al, 'S'
    je .move_down

    cmp al, 'a'
    je .move_left
    cmp al, 'A'
    je .move_left

    cmp al, 'd'
    je .move_right
    cmp al, 'D'
    je .move_right

    cmp al, 'q'
    je .quit
    cmp al, 'Q'
    je .quit
    ret

.move_up:
    ; Prevent 180 reverse if moving down
    cmp dword [dir_y], 1        ; Moving down (+1)?
    je .no_input                ; Ignore upward reversal
    mov dword [dir_x], 0        ; Set velocity vector (0, -1)
    mov dword [dir_y], -1
    ret

.move_down:
    cmp dword [dir_y], -1       ; Moving up (-1)?
    je .no_input
    mov dword [dir_x], 0        ; Set velocity vector (0, +1)
    mov dword [dir_y], 1
    ret

.move_left:
    cmp dword [dir_x], 1        ; Moving right (+1)?
    je .no_input
    mov dword [dir_x], -1       ; Set velocity vector (-1, 0)
    mov dword [dir_y], 0
    ret

.move_right:
    cmp dword [dir_x], -1       ; Moving left (-1)?
    je .no_input
    mov dword [dir_x], 1        ; Set velocity vector (+1, 0)
    mov dword [dir_y], 0
    ret

.quit:
    mov byte [game_over], 1     ; Signal main loop to terminate
.no_input:
    ret

; ------------------------------------------------------------------------------
; Game Logic: Update Snake Positions & Collisions
; CPU: Shifts snake_x/y[i] = snake_x/y[i-1] backwards via SIB addressing,
;      advances head, checks bounds & self-overlap, spawns food via DIV EBX.
; ------------------------------------------------------------------------------
update_game:
    ; Shift tail segments forward: segment[i] = segment[i - 1]
    mov ecx, [snake_len]        ; ECX = snake_len (zero-extends RCX)
    dec ecx                     ; ECX = len - 1 (start at tail)

.shift_loop:
    cmp ecx, 0                  ; Reached index 0 (head)?
    jle .update_head
    mov eax, [snake_x + rcx*4 - 4] ; Read snake_x[i-1] (SIB: base + RCX*4 - 4)
    mov [snake_x + rcx*4], eax     ; Write snake_x[i]
    mov eax, [snake_y + rcx*4 - 4] ; Read snake_y[i-1]
    mov [snake_y + rcx*4], eax     ; Write snake_y[i]
    dec ecx                     ; i-- (updates RFLAGS; RCX upper 32 bits remain 0)
    jmp .shift_loop

.update_head:
    ; Update head: snake_x[0] += dir_x, snake_y[0] += dir_y
    mov eax, [snake_x]          ; EAX = head X
    add eax, [dir_x]            ; EAX += dir_x (updates RFLAGS)
    mov [snake_x], eax          ; Store new head X

    mov eax, [snake_y]          ; EAX = head Y
    add eax, [dir_y]            ; EAX += dir_y
    mov [snake_y], eax          ; Store new head Y

    ; Check Wall Collisions (X in 0..BOARD_W-1, Y in 0..BOARD_H-1)
    cmp dword [snake_x], 0      ; Signed compare: SF != OF if < 0
    jl .collision
    cmp dword [snake_x], BOARD_W
    jge .collision
    cmp dword [snake_y], 0
    jl .collision
    cmp dword [snake_y], BOARD_H
    jge .collision

    ; Check Self-Collision
    mov ecx, 1                  ; ECX = 1 (skip head at index 0)
.self_loop:
    cmp ecx, [snake_len]
    jge .check_food_collision
    mov eax, [snake_x]
    cmp eax, [snake_x + rcx*4]  ; Head X == segment[ECX] X?
    jne .next_self
    mov eax, [snake_y]
    cmp eax, [snake_y + rcx*4]  ; Head Y == segment[ECX] Y?
    je .collision               ; Both match -> self collision
.next_self:
    inc ecx
    jmp .self_loop

.check_food_collision:
    mov eax, [snake_x]
    cmp eax, [food_x]
    jne .done_update
    mov eax, [snake_y]
    cmp eax, [food_y]
    jne .done_update

    ; Ate food! Grow snake & increment score
    inc dword [snake_len]       ; snake_len++ in RAM
    add dword [score], 10       ; score += 10 in RAM

    ; Spawn new food (deterministic pseudo-random wrap)
    mov eax, [food_x]
    imul eax, 7                 ; EAX = food_x * 7 (signed 32-bit multiply)
    add eax, 13                 ; EAX = food_x * 7 + 13
    xor edx, edx                ; Zero EDX for 64-bit dividend EDX:EAX
    mov ebx, BOARD_W - 2        ; Divisor = 38
    div ebx                     ; Unsigned divide EDX:EAX / EBX -> EAX=quot, EDX=rem (0..37)
    inc edx                     ; EDX = 1..38 (inside walls)
    mov [food_x], edx

    mov eax, [food_y]
    imul eax, 11                ; EAX = food_y * 11
    add eax, 17                 ; EAX = food_y * 11 + 17
    xor edx, edx                ; Zero EDX before DIV
    mov ebx, BOARD_H - 2        ; Divisor = 18
    div ebx                     ; EDX = (food_y * 11 + 17) % 18
    inc edx                     ; EDX = 1..18
    mov [food_y], edx

.done_update:
    ret

.collision:
    mov byte [game_over], 1
    ret

; ------------------------------------------------------------------------------
; Main Program Entry Point
; ------------------------------------------------------------------------------
_start:
    ; Initialize Snake Head at (10, 10)
    mov dword [snake_x], 10
    mov dword [snake_y], 10

    ; Initial body segments
    mov dword [snake_x + 4], 9
    mov dword [snake_y + 4], 10
    mov dword [snake_x + 8], 8
    mov dword [snake_y + 8], 10
    mov dword [snake_x + 12], 7
    mov dword [snake_y + 12], 10

    ; Initial food position
    mov dword [food_x], 25
    mov dword [food_y], 8

    ; Setup raw terminal mode
    call set_raw_terminal

.game_loop:
    cmp byte [game_over], 0     ; Check termination flag
    jne .end_game

    call render_board           ; Draw 20x40 grid to stdout
    call process_input          ; Non-blocking stdin poll
    call update_game            ; Advance snake & check collisions

    ; Frame delay: sys_nanosleep(80ms)
    mov rax, 35                 ; RAX = 35 (Linux sys_nanosleep)
    lea rdi, [frame_delay]      ; RDI = &timespec {0, 80000000}
    xor rsi, rsi                ; RSI = NULL (no remaining-time struct)
    syscall                     ; Ring-3 -> Ring-0: kernel sleeps thread for 80ms

    jmp .game_loop

.end_game:
    call restore_terminal       ; Restore canonical + echo tty settings

    ; Print Game Over notification
    lea rdi, [msg_gameover]
    mov rsi, len_gameover
    call print_str

    ; Clean Exit
    mov rax, 60                 ; RAX = 60 (Linux sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit status)
    syscall                     ; Terminate process
