; ==============================================================================
; Program: render_pattern.asm
; Description: Generates a 256x256 24-bit RGB graphical image (PPM P6 format)
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — 2D Pixel Rasterizer & Sequential .bss Framebuffer:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ RBX = y (0..255), RCX = x (0..255), RDI = &pixel_buf[0]                 │
;   │   .y_loop -> .x_loop:                                                   │
;   │     [RDI+0] <── CL      (Red   = x)                                     │
;   │     [RDI+1] <── BL      (Green = y)                                     │
;   │     [RDI+2] <── CL ^ BL (Blue  = x ^ y, XOR fractal)                    │
;   │     RDI += 3            (24-bit RGB stride; 65,536 pixels = 196,608B)   │
;   │        │                                                                │
;   │        ▼  (Sequential write-combining friendly stores into .bss)        │
;   │ sys_open("canvas.ppm", O_CREAT|O_WRONLY|O_TRUNC=577, 0644o) ──> RAX=fd  │
;   │ sys_write(fd, header, 15)        ──> writes "P6\n256 256\n255\n"         │
;   │ sys_write(fd, pixel_buf, 196608) ──> flushes framebuffer to kernel VFS  │
;   │ sys_close(fd) ──> sys_exit(0)                                           │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <fcntl.h>
; #include <unistd.h>
; #include <stdint.h>
;
; static uint8_t pixel_buf[256 * 256 * 3]; // 196,608 bytes (256x256 24-bit RGB)
;
; int main(void) {
;     // 1. Generate pixel data (fractal pattern)
;     size_t ptr = 0;
;     for (uint32_t y = 0; y < 256; y++) {
;         for (uint32_t x = 0; x < 256; x++) {
;             pixel_buf[ptr++] = (uint8_t)x;           // Red: X coordinate
;             pixel_buf[ptr++] = (uint8_t)y;           // Green: Y coordinate
;             pixel_buf[ptr++] = (uint8_t)(x ^ y);     // Blue: X XOR Y (fractal)
;         }
;     }
;
;     // 2. Open canvas.ppm file
;     int fd = open("canvas.ppm", O_CREAT | O_WRONLY | O_TRUNC, 0644);
;
;     // 3. Write PPM P6 Header
;     const char header[] = "P6\n256 256\n255\n";
;     write(fd, header, sizeof(header) - 1);
;
;     // 4. Write pixel buffer
;     write(fd, pixel_buf, sizeof(pixel_buf));
;     close(fd);
;
;     write(STDOUT_FILENO, "[+] Rendered 256x256 image to canvas.ppm successfully!\n", 56);
;     _exit(0);
; }
; ==============================================================================

section .data
    filename: db "canvas.ppm", 0

    ; PPM Header: P6 format, 256 width, 256 height, 255 max color
    header:   db "P6", 10, "256 256", 10, "255", 10
    header_len: equ $ - header

    msg_done: db "[+] Rendered 256x256 image to canvas.ppm successfully!", 10
    len_done: equ $ - msg_done

section .bss
    fd:        resq 1
    ; 256 * 256 pixels * 3 bytes (R, G, B) = 196,608 bytes
    pixel_buf: resb 196608

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. GENERATE PIXEL DATA IN MEMORY
    ; Color formula: Red = X, Green = Y, Blue = (X XOR Y)
    ; C equivalent:
    ;   for (int y = 0; y < 256; y++) {
    ;       for (int x = 0; x < 256; x++) {
    ;           *p++ = x; *p++ = y; *p++ = x ^ y;
    ;       }
    ;   }
    ; --------------------------------------------------------------------------
    lea rdi, [pixel_buf]        ; RDI = &pixel_buf[0] (write cursor in 196KB .bss buffer)
    xor rbx, rbx                ; RBX = y = 0 (outer row counter, 0..255)

.y_loop:
    cmp rbx, 256                ; Virtual sub (y - 256): fuses with jge
    jge .done_rendering         ; Exit when y == 256 (SF == OF)

    xor rcx, rcx                ; RCX = x = 0 (inner column counter, 0..255)

.x_loop:
    cmp rcx, 256                ; Virtual sub (x - 256): fuses with jge
    jge .next_row               ; End of row when x == 256

    ; Compute Red: X coordinate
    mov byte [rdi], cl          ; Store 8-bit Red = CL (low byte of X) -> [RDI]
    inc rdi                     ; Advance write cursor +1 byte

    ; Compute Green: Y coordinate
    mov byte [rdi], bl          ; Store 8-bit Green = BL (low byte of Y) -> [RDI]
    inc rdi                     ; Advance write cursor +1 byte

    ; Compute Blue: X XOR Y (creates classic demoscene fractal pattern!)
    mov al, cl                  ; AL = (uint8_t)X (partial 8-bit reg write)
    xor al, bl                  ; AL = X ^ Y (bitwise XOR)
    mov byte [rdi], al          ; Store 8-bit Blue -> [RDI]
    inc rdi                     ; Advance write cursor +1 byte

    inc rcx                     ; x++
    jmp .x_loop                 ; Next column (256 iterations per row)

.next_row:
    inc rbx                     ; y++
    jmp .y_loop                 ; Next row (256 rows total)

.done_rendering:
    ; --------------------------------------------------------------------------
    ; 2. CREATE / OPEN PPM FILE ON DISK
    ; C equivalent: int fd = open("canvas.ppm", O_CREAT|O_WRONLY|O_TRUNC, 0644);
    ; --------------------------------------------------------------------------
    mov rax, 2                  ; RAX = SYS_open (2)
    lea rdi, [filename]         ; RDI = &"canvas.ppm"
    mov rsi, 577                ; RSI = O_CREAT(64) | O_WRONLY(1) | O_TRUNC(512) = 577
    mov rdx, 0644o              ; RDX = file mode 0644 octal (rw-r--r--)
    syscall                     ; Ring-3 -> Ring-0: opens/truncates file -> RAX = fd

    cmp rax, 0                  ; Check for -errno (SF=1 if RAX < 0)
    jl  .error                  ; Branch to error exit on failure
    mov [fd], rax               ; Save fd -> .bss[fd]

    ; --------------------------------------------------------------------------
    ; 3. WRITE PPM P6 HEADER (15 bytes)
    ; C equivalent: write(fd, header, header_len);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, [fd]               ; RDI = fd
    lea rsi, [header]           ; RSI = &"P6\n256 256\n255\n"
    mov rdx, header_len         ; RDX = 15 bytes
    syscall                     ; Ring-3 -> Ring-0: writes PPM header

    ; --------------------------------------------------------------------------
    ; 4. WRITE 196,608 BYTES OF PIXEL DATA
    ; C equivalent: write(fd, pixel_buf, 196608);
    ; --------------------------------------------------------------------------
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, [fd]               ; RDI = fd
    lea rsi, [pixel_buf]        ; RSI = &pixel_buf[0]
    mov rdx, 196608             ; RDX = 256 * 256 * 3 = 196,608 bytes
    syscall                     ; Ring-3 -> Ring-0: writes entire RGB framebuffer

    ; --------------------------------------------------------------------------
    ; 5. CLOSE FILE
    ; C equivalent: close(fd);
    ; --------------------------------------------------------------------------
    mov rax, 3                  ; RAX = SYS_close (3)
    mov rdi, [fd]               ; RDI = fd
    syscall                     ; Ring-3 -> Ring-0: flushes & closes file descriptor

    ; Print success confirmation
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    lea rsi, [msg_done]         ; RSI = &msg_done[0]
    mov rdx, len_done           ; RDX = 56 bytes
    syscall                     ; Ring-3 -> Ring-0: prints confirmation

    ; Exit
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0: _exit(0)

.error:
    mov rax, 60                 ; RAX = SYS_exit (60)
    mov rdi, 1                  ; RDI = 1 (error exit status)
    syscall                     ; Ring-3 -> Ring-0: _exit(1)
