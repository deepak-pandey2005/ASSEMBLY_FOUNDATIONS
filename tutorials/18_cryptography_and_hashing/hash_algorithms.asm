; ==============================================================================
; Program: hash_algorithms.asm
; Description: Implementation of DJB2 and FNV-1a hashing algorithms in assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <stdint.h>
; #include <stdio.h>
; #include <unistd.h>
;
; uint64_t djb2_hash(const char *str) {
;     uint64_t hash = 5381;
;     while (*str != '\0') {
;         // hash * 33 ^ c
;         hash = ((hash << 5) + hash) ^ (uint64_t)(unsigned char)(*str);
;         str++;
;     }
;     return hash;
; }
;
; int main(void) {
;     const char target_str[] = "antigravity";
;     uint64_t h = djb2_hash(target_str);
;     printf("[+] DJB2 Hash (hex): 0x%016lx\n", h);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (DJB2 Shift-Add-XOR Pipeline & Hex Nibbles Output):
; ------------------------------------------------------------------------------
;   [1] djb2_hash(RDI = "antigravity"):
;       RAX = 5381 (0x1505)
;       +-------------------------------------------------------------------+
;       | .loop: movzx rcx, byte [rdi]  (zero-extends 8-bit char -> 64-bit) |
;       |        test cl, cl -> jz .done (macro-op fused; '\0' exits loop)  |
;       |                                                                   |
;       |        RAX ----+----> [ shl rdx, 5 ] (hash * 32)                  |
;       |                |            |                                     |
;       |                +-----> [ add rax, rdx ] (hash * 33; no imul!)     |
;       |                             |                                     |
;       |   RCX (char) --------> [ xor rax, rcx ] (hash = hash*33 ^ c)      |
;       |                             |                                     |
;       |                        [ inc rdi ] -> jmp .loop                   |
;       +-------------------------------------------------------------------+
;
;   [2] print_hex_64(RAX = 64-bit hash):
;       Extracts 16 nibbles (4 bits each) from LSB to MSB, writing right-to-left:
;       hex_output[15] <--- [hex_chars + (RAX & 0x0F)] ; RAX >>= 4 ; repeat x16
;       [sys_write(1, hex_output, 16)] -> [sys_write(1, "\n", 1)] -> [sys_exit(0)]
; ==============================================================================

section .data
    target_str: db "antigravity", 0

    msg_djb2:   db "[+] DJB2 Hash (hex): 0x"
    len_djb2:   equ $ - msg_djb2

    newline:    db 10

    hex_chars:  db "0123456789abcdef"

section .bss
    hex_output: resb 16         ; 16-byte buffer for ASCII hex representation of 64-bit hash

section .text
global _start

; ------------------------------------------------------------------------------
; Routine: djb2_hash
; Input: RDI = pointer to null-terminated string (const char *str)
; Output: RAX = 64-bit hash (uint64_t)
; Clobbers: RCX, RDX, RDI, RFLAGS
;
; C equivalent:
;   uint64_t hash = 5381;
;   while (*str) { hash = ((hash << 5) + hash) ^ *str++; }
;   return hash;
; ------------------------------------------------------------------------------
djb2_hash:
    mov rax, 5381               ; RAX = 5381 (DJB2 initial prime seed 0x1505)
.loop:
    movzx rcx, byte [rdi]       ; Zero-extend 1 byte at [RDI] into 64-bit RCX (breaks false dep on RCX)
    test cl, cl                 ; Bitwise AND (CL & CL): sets ZF=1 if byte == 0 (shorter than cmp cl, 0)
    jz .done                    ; Macro-op fused with test: exit loop when ZF == 1 ('\0' reached)

    ; Compute (hash * 33) using shift + add (1-cycle ALU ops instead of 3-cycle imul):
    mov rdx, rax                ; RDX = current hash
    shl rdx, 5                  ; RDX = hash * 32 (left-shift by 5 bits)
    add rax, rdx                ; RAX = (hash * 32) + hash = hash * 33
    xor rax, rcx                ; RAX = (hash * 33) ^ (uint64_t)c

    inc rdi                     ; Advance string pointer to next byte (preserves CF, updates ZF/SF/OF)
    jmp .loop                   ; Repeat for next character
.done:
    ret                         ; Pop 64-bit return address from [RSP]; hash returned in RAX

; ------------------------------------------------------------------------------
; Routine: print_hex_64
; Input: RAX = 64-bit integer to print in hexadecimal
; Clobbers: RAX, RCX, RDX, RDI, RSI, R11 (via syscall)
; C equivalent: printf("%016lx\n", val);
; ------------------------------------------------------------------------------
print_hex_64:
    mov rcx, 16                 ; Loop counter = 16 hex nibbles (16 * 4 = 64 bits)
    lea rdi, [hex_output + 15]  ; RDI points to last byte of hex_output (fill LSB -> MSB right-to-left)
.hex_loop:
    mov rdx, rax                ; Copy remaining 64-bit hash value to RDX
    and rdx, 0x0F               ; Mask lowest 4 bits (nibble 0..15)
    mov dl, [hex_chars + rdx]   ; Table lookup: DL = ASCII char '0'..'f' (base + index addressing)
    mov [rdi], dl               ; Store ASCII hex digit into hex_output[i]
    shr rax, 4                  ; Logical right-shift RAX by 4 bits (next nibble into bits 3..0)
    dec rdi                     ; Move output pointer 1 byte left
    dec rcx                     ; Decrement nibble counter (sets ZF=1 when RCX reaches 0)
    jnz .hex_loop               ; Macro-op fused with dec rcx: loop while RCX != 0

    ; Write 16 hex characters to stdout via Linux syscall
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [hex_output]       ; RSI = address of 16-byte hex buffer
    mov rdx, 16                 ; RDX = 16 bytes
    syscall                     ; Ring-3 -> Ring-0 kernel transition (clobbers RCX, R11)

    ; Write trailing newline character
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [newline]          ; RSI = address of '\n'
    mov rdx, 1                  ; RDX = 1 byte
    syscall                     ; Ring-3 -> Ring-0 kernel transition
    ret                         ; Return to _start

; ------------------------------------------------------------------------------
; Program Entry Point: int main(void)
; ------------------------------------------------------------------------------
_start:
    ; Print message prefix: "[+] DJB2 Hash (hex): 0x"
    mov rax, 1                  ; RAX = 1 (sys_write)
    mov rdi, 1                  ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_djb2]         ; RSI = prefix string address
    mov rdx, len_djb2           ; RDX = prefix byte length
    syscall                     ; Ring-3 -> Ring-0 kernel transition

    ; Compute DJB2 hash of target_str ("antigravity")
    lea rdi, [target_str]       ; RDI = pointer to target_str
    call djb2_hash              ; Result returned in RAX

    ; Print 64-bit hash value in hex + newline
    call print_hex_64           ; Consumes RAX, prints 16 hex chars + '\n'

    ; Clean exit via sys_exit(0)
    mov rax, 60                 ; RAX = 60 (sys_exit)
    xor rdi, rdi                ; RDI = 0 (exit code 0)
    syscall                     ; Terminate process (does not return)
