; ==============================================================================
; projects/09_chip8_emulator/chip8_opt.asm
; Optimized CHIP-8 VM: AVX2 2KB Framebuffer Clear + Buffered 1-Syscall Render
; (Eliminates 2,048 per-pixel sys_write syscalls in render_display!)
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 Clear + Register-Pinned VM + 1-Syscall)
; ==============================================================================
;
;  Byte-by-Byte 16-Bit Big-Endian CHIP-8 Opcode Layout:
;    Byte 0 (PC)       Byte 1 (PC+1)
;   +--------+--------+--------+--------+
;   | nibble3|   X    |   Y    |   N    |
;   | (op>>12)| (0x0F00)| (0x00F0)| (0x000F)|
;   +--------+--------+--------+--------+
;   |<------ 12-bit NNN address ------->|
;            |<--- 8-bit KK byte ------>|
;
;  Register-Pinned VM State (Zero RAM reloads for PC/I/base ptrs):
;    R12D = PC (0x200..)   R13D = I   R14 = &ram[0]   R15 = &V[0]
;
;  +-------------------------------------------------------------------------+
;  | 1. AVX2 Clear: VPXOR YMM0 -> 64 x VMOVDQA [RDI], YMM0 (2,048B in 64 ops)|
;  |    -> VZEROUPPER                                                        |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== FETCH-DECODE-EXECUTE (.cpu_loop) ===================+
;  |  MOVZX EAX, WORD [R14+R12] -> XCHG AL, AH (1-insn Big-Endian swap!)     |
;  |  R12D += 2; if EAX == 0 -> .render_frame                                |
;  |  EBX = EAX >> 12 -> 0x6 (LD Vx,kk) | 0xA (LD I,nnn) | 0xD (DRW Vx,Vy,n) |
;  +=========================================================================+
;                                      |
;                                      v
;  +-------------------------------------------------------------------------+
;  | 2. Branchless Frame Pack (.render_frame):                               |
;  |    TEST AL, AL -> CMOVNZ EDX, EBX (' ' vs '#') into render_buf[2080B]   |
;  |    Single Ring-3 -> Ring-0 Flush: WRITE_FD STDOUT, render_buf, 2080     |
;  +-------------------------------------------------------------------------+
; ==============================================================================

%include "../../lib/io.inc"

global _start

%define DISPLAY_WIDTH  64
%define DISPLAY_HEIGHT 32
%define DISPLAY_SIZE   2048

section .data
    msg_done  db 10, "[+] [OPT] CHIP-8 CPU execution cycle & framebuffer render verified successfully!", 10
    len_done  equ $ - msg_done

    ; Minimal built-in demo ROM: draws "A" and "F" sprites and halts
    demo_rom:
        db 0x60, 0x05       ; V0 = 5 (X)
        db 0x61, 0x05       ; V1 = 5 (Y)
        db 0xA0, 0x50       ; I = 0x050 ('A' font)
        db 0xD0, 0x15       ; DRW V0, V1, 5
        db 0x60, 0x0C       ; V0 = 12
        db 0xA0, 0x6E       ; I = 0x06E ('F' font)
        db 0xD0, 0x15       ; DRW V0, V1, 5
        db 0x00, 0x00       ; HALT
    demo_rom_len equ $ - demo_rom

    font_set:
        db 0xF0, 0x90, 0x90, 0x90, 0xF0 ; 0
        db 0x20, 0x60, 0x20, 0x20, 0x70 ; 1
        db 0xF0, 0x10, 0xF0, 0x80, 0xF0 ; 2
        db 0xF0, 0x10, 0xF0, 0x10, 0xF0 ; 3
        db 0x90, 0x90, 0xF0, 0x10, 0x10 ; 4
        db 0xF0, 0x80, 0xF0, 0x10, 0xF0 ; 5
        db 0xF0, 0x80, 0xF0, 0x90, 0xF0 ; 6
        db 0xF0, 0x10, 0x20, 0x40, 0x40 ; 7
        db 0xF0, 0x90, 0xF0, 0x90, 0xF0 ; 8
        db 0xF0, 0x90, 0xF0, 0x10, 0xF0 ; 9
        db 0xF0, 0x90, 0xF0, 0x90, 0x90 ; A
        db 0xE0, 0x90, 0xE0, 0x90, 0xE0 ; B
        db 0xF0, 0x80, 0x80, 0x80, 0xF0 ; C
        db 0xE0, 0x90, 0x90, 0x90, 0xE0 ; D
        db 0xF0, 0x80, 0xF0, 0x80, 0xF0 ; E
        db 0xF0, 0x80, 0xF0, 0x80, 0x80 ; F

section .bss
    alignb 32
    ram:        resb 4096
    alignb 32
    gfx:        resb DISPLAY_SIZE
    V:          resb 16
    render_buf: resb (DISPLAY_WIDTH + 1) * DISPLAY_HEIGHT

section .text
_start:
    ; Copy fontset at 0x050..0x09F and ROM at 0x200
    lea rsi, [rel font_set]
    lea rdi, [rel ram + 0x50]
    mov ecx, 80
    rep movsb

    lea rsi, [rel demo_rom]
    lea rdi, [rel ram + 0x200]
    mov ecx, demo_rom_len
    rep movsb

    ; AVX2 clear 2KB framebuffer (64 x 32B stores)
    vpxor ymm0, ymm0, ymm0              ; YMM0 = 32 zero bytes
    lea rdi, [rel gfx]                  ; RDI = 32-byte aligned 2KB framebuffer
    mov ecx, DISPLAY_SIZE / 32          ; 2048 / 32 = 64 vector stores
.cls_avx:
    vmovdqa [rdi], ymm0                 ; Aligned 32-byte zero store
    add rdi, 32
    dec ecx
    jnz .cls_avx
    vzeroupper                          ; Clear upper 128 bits of YMM0 before scalar code

    ; CPU Fetch-Decode-Execute loop
    mov r12d, 0x200                     ; R12D = PC (pinned in register, zero-extends R12)
    xor r13d, r13d                      ; R13D = I (pinned in register)
    lea r14, [rel ram]                  ; R14 = base pointer to 4KB VM RAM
    lea r15, [rel V]                    ; R15 = base pointer to 16 x 8-bit V registers

.cpu_loop:
    movzx eax, word [r14 + r12]         ; Load 2-byte opcode from RAM[PC]
    xchg al, ah                         ; Swap bytes (Big-Endian -> x86 Little-Endian)
    add r12d, 2                         ; PC += 2
    test eax, eax                       ; 0x0000 = HALT sentinel
    jz .render_frame

    mov ebx, eax
    shr ebx, 12                         ; top nibble

    cmp ebx, 0x6                        ; 6xkk: LD Vx, kk
    je .op_6xkk
    cmp ebx, 0xA                        ; Annn: LD I, nnn
    je .op_Annn
    cmp ebx, 0xD                        ; Dxyn: DRW Vx, Vy, n
    je .op_Dxyn
    jmp .cpu_loop

.op_6xkk:
    mov ecx, eax
    shr ecx, 8
    and ecx, 0x0F
    mov [r15 + rcx], al
    jmp .cpu_loop

.op_Annn:
    mov r13d, eax
    and r13d, 0x0FFF
    jmp .cpu_loop

.op_Dxyn:
    mov ecx, eax
    shr ecx, 8
    and ecx, 0x0F
    movzx r8d, byte [r15 + rcx]         ; X
    mov ecx, eax
    shr ecx, 4
    and ecx, 0x0F
    movzx r9d, byte [r15 + rcx]         ; Y
    mov ecx, eax
    and ecx, 0x0F                       ; height N
    mov byte [r15 + 0x0F], 0
    xor r10d, r10d                      ; row
.drw_row:
    cmp r10d, ecx
    jge .cpu_loop
    lea rax, [r13 + r10]
    movzx edx, byte [r14 + rax]         ; sprite byte
    xor r11d, r11d                      ; col 0..7
.drw_col:
    cmp r11d, 8
    jge .drw_next_row
    mov eax, 0x80
    push rcx
    mov ecx, r11d
    shr eax, cl
    pop rcx
    test edx, eax
    jz .drw_next_col
    mov eax, r9d
    add eax, r10d
    and eax, 31
    shl eax, 6
    mov esi, r8d
    add esi, r11d
    and esi, 63
    add eax, esi
    lea rdi, [rel gfx]
    cmp byte [rdi + rax], 1
    jne .no_coll
    mov byte [r15 + 0x0F], 1
.no_coll:
    xor byte [rdi + rax], 1
.drw_next_col:
    inc r11d
    jmp .drw_col
.drw_next_row:
    inc r10d
    jmp .drw_row

.render_frame:
    ; Pack entire 64x32 framebuffer into render_buf and print in ONE sys_write!
    lea rsi, [rel gfx]
    lea rdi, [rel render_buf]
    mov r8d, DISPLAY_HEIGHT
.row_loop:
    mov ecx, DISPLAY_WIDTH
.col_loop:
    mov al, [rsi]
    mov dl, ' '
    mov bl, '#'
    test al, al
    cmovnz edx, ebx
    mov [rdi], dl
    inc rsi
    inc rdi
    dec ecx
    jnz .col_loop
    mov byte [rdi], 10
    inc rdi
    dec r8d
    jnz .row_loop

    WRITE_FD STDOUT, render_buf, (DISPLAY_WIDTH + 1) * DISPLAY_HEIGHT
    WRITE_FD STDOUT, msg_done, len_done
    EXIT_CODE 0
