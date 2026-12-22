; ==============================================================================
; tutorials/26_terminal_graphics_and_raw_io/ansi_canvas_opt.asm
; Optimized Single-Syscall ANSI Terminal Canvas (batches entire frame in RAM)
; ==============================================================================
;
; CPU EXECUTION VISUAL (Userspace Framebuffer Batching & Single-Syscall Flush):
; ------------------------------------------------------------------------------
;   Instead of 136+ Ring-3<->Ring-0 syscalls (1 per char/row), everything is
;   rendered into [canvas_buf] in L1d cache and flushed with ONE sys_write:
;
;   [ rep movsb ] ---> Copies hdr_seq (ANSI cyan banner) -> [canvas_buf], RDI+=len
;       |
;       v  Nested 8x16 Checkerboard Loop (zero syscalls inside loop!):
;   +-----------------------------------------------------------------------+
;   | r8d = row (0..7), r9d = col (0..15)                                   |
;   | eax = (r8d ^ r9d) & 1       (parity bit: 0 -> '#', 1 -> '.')          |
;   | dl = '#', bl = '.'                                                    |
;   | test eax, eax -> cmovnz edx, ebx   (branchless select: no mispredict!)|
;   | [rdi++] = dl ; after 16 cols: [rdi++] = '\n' (10)                     |
;   +-----------------------------------------------------------------------+
;       |
;       v  .flush:
;   [ rdx = rdi - &canvas_buf ] -> 1x sys_write(1, canvas_buf, rdx) -> EXIT 0
; ==============================================================================
%include "../../lib/io.inc"

section .data
    hdr_seq: db 27, "[1;36m=== [OPT 1-SYSCALL ANSI CANVAS] ===", 27, "[0m", 10
    len_hdr: equ $ - hdr_seq

section .bss
    canvas_buf: resb 2048               ; 2KB userspace framebuffer in BSS

section .text
global _start
_start:
    ; Copy ANSI header into [canvas_buf] using hardware string move (ERMSB)
    lea rdi, [rel canvas_buf]           ; RDI = destination cursor in framebuffer
    lea rsi, [rel hdr_seq]              ; RSI = source ANSI header
    mov ecx, len_hdr                    ; ECX = byte count (zeros upper RCX)
    rep movsb                           ; Copy ECX bytes [RSI++] -> [RDI++] (DF=0)

    ; Build an 8x16 checkerboard into canvas_buf in RAM (zero syscalls in loop)
    xor r8d, r8d                        ; r8d = row = 0 (32-bit xor zeros upper R8)
.row:
    cmp r8d, 8                          ; Check row < 8
    jge .flush                          ; Exit outer loop when row >= 8
    xor r9d, r9d                        ; r9d = col = 0
.col:
    cmp r9d, 16                         ; Check col < 16
    jge .eol                            ; End of row when col >= 16
    mov eax, r8d                        ; EAX = row
    xor eax, r9d                        ; EAX = row ^ col
    and eax, 1                          ; EAX = (row ^ col) & 1 (parity: 0 or 1)
    mov dl, '#'                         ; Candidate char for even parity
    mov bl, '.'                         ; Candidate char for odd parity
    test eax, eax                       ; Set ZF=1 if parity == 0
    cmovnz edx, ebx                     ; Branchless select: if (parity != 0) EDX = EBX ('.')
    mov [rdi], dl                       ; Write pixel char into RAM framebuffer
    inc rdi                             ; Advance framebuffer cursor
    inc r9d                             ; col++
    jmp .col                            ; Next column
.eol:
    mov byte [rdi], 10                  ; Append '\n' at end of row
    inc rdi                             ; Advance framebuffer cursor
    inc r8d                             ; row++
    jmp .row                            ; Next row

.flush:
    lea rsi, [rel canvas_buf]           ; RSI = start of batched framebuffer
    mov rdx, rdi                        ; RDX = current end cursor
    sub rdx, rsi                        ; RDX = exact byte length (end - start)
    mov eax, SYS_WRITE                  ; RAX = 1 (sys_write)
    mov edi, STDOUT                     ; RDI = 1 (STDOUT_FILENO)
    syscall                             ; Single Ring-3 -> Ring-0 flush of entire UI!
    EXIT_CODE 0                         ; Exit 0 cleanly
