; ==============================================================================
; Program: base64_encoder.asm
; Description: High-performance binary to Base64 encoder in pure x86-64 assembly
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — 24-bit -> 4x6-bit Bitfield Splitting & LUT Lookup:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ 3 Input Bytes (24b): [ b0: 765432 | 10 ] [ b1: 7654 | 3210 ] [ b2: .. ] │
;   │                        \________/   \_____________/   \________/  \___/ │
;   │ 4 x 6-bit Indices:       idx0          idx1            idx2       idx3  │
;   │                            │             │               │          │   │
;   │                            ▼             ▼               ▼          ▼   │
;   │ LUT [b64_table + R9]:    d[0]          d[1]            d[2]       d[3]  │
;   │                                                                         │
;   │ Register Roles:                                                         │
;   │   RSI = src ptr (+3/iter), RDI = dst ptr (+4/iter), RCX = rem (-3/iter) │
;   │   EAX/EBX/EDX = zero-ext b0/b1/b2 (movzx), R9/R11 = 6-bit mask temps    │
;   │   Tail (RCX == 1 or 2): emits '=' / '==' padding -> sys_write(1, buf)   │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <stdint.h>
; #include <string.h>
;
; static const char b64_table[] =
;     "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
;
; static const char input_text[] = "Assembly Language Powers The World!";
; static char encoded_buf[128];
;
; size_t base64_encode(const uint8_t *src, size_t len, char *dst) {
;     size_t out_len = 0;
;     size_t rem = len;
;     const uint8_t *s = src;
;     char *d = dst;
;
;     // 1. Process 3-byte blocks -> 4 Base64 characters
;     while (rem >= 3) {
;         uint32_t b0 = s[0], b1 = s[1], b2 = s[2];
;         d[0] = b64_table[(b0 >> 2) & 0x3F];
;         d[1] = b64_table[((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)];
;         d[2] = b64_table[((b1 & 0x0F) << 2) | ((b2 >> 6) & 0x03)];
;         d[3] = b64_table[b2 & 0x3F];
;         s += 3; d += 4; rem -= 3; out_len += 4;
;     }
;
;     // 2. Handle 1 or 2 leftover bytes with '=' padding
;     if (rem == 2) {
;         uint32_t b0 = s[0], b1 = s[1];
;         d[0] = b64_table[(b0 >> 2) & 0x3F];
;         d[1] = b64_table[((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)];
;         d[2] = b64_table[(b1 & 0x0F) << 2];
;         d[3] = '=';
;         out_len += 4;
;     } else if (rem == 1) {
;         uint32_t b0 = s[0];
;         d[0] = b64_table[(b0 >> 2) & 0x3F];
;         d[1] = b64_table[(b0 & 0x03) << 4];
;         d[2] = '=';
;         d[3] = '=';
;         out_len += 4;
;     }
;     return out_len;
; }
;
; int main(void) {
;     size_t out_len = base64_encode((const uint8_t *)input_text, strlen(input_text), encoded_buf);
;     write(STDOUT_FILENO, encoded_buf, out_len);
;     write(STDOUT_FILENO, "\n", 1);
;     _exit(0);
; }
; ==============================================================================

section .data
    b64_table: db "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

    input_text: db "Assembly Language Powers The World!"
    input_len:  equ $ - input_text

    newline: db 10

section .bss
    ; Output takes ceil(len / 3) * 4 bytes
    encoded_buf: resb 128
    encoded_len: resq 1

section .text
global _start

_start:
    lea rsi, [input_text]       ; RSI = &input_text[0] (source read cursor)
    lea rdi, [encoded_buf]      ; RDI = &encoded_buf[0] (destination write cursor)
    mov rcx, input_len          ; RCX = remaining input bytes (35)
    xor r8, r8                  ; R8 = out_len = 0 (dependency-breaking zero idiom)

.encode_loop:
    cmp rcx, 3                  ; Virtual sub (RCX - 3): fuses with jl
    jl .handle_tail             ; Fewer than 3 bytes left -> handle 0, 1, or 2 tail bytes

    ; Load 3 input bytes: b0, b1, b2
    movzx eax, byte [rsi]       ; EAX = zero-extended s[0] (clears bits [63:8])
    movzx ebx, byte [rsi + 1]   ; EBX = zero-extended s[1]
    movzx edx, byte [rsi + 2]   ; EDX = zero-extended s[2]

    ; char 1: (b0 >> 2) & 0x3F
    mov r9d, eax                ; R9D = b0 (32-bit write zeroes R9[63:32] for SIB LUT!)
    shr r9d, 2                  ; R9D = b0[7:2] (top 6 bits)
    and r9d, 0x3F               ; Mask to 0..63
    mov r10b, [b64_table + r9]  ; LUT load: 1 byte from L1d cache -> R10B
    mov [rdi], r10b             ; Store Base64 char 0 -> dst[0]

    ; char 2: ((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)
    mov r9d, eax                ; R9D = b0 (zeroes R9[63:32])
    and r9d, 0x03               ; Isolate b0[1:0]
    shl r9d, 4                  ; Shift to bits [5:4]
    mov r11d, ebx               ; R11D = b1
    shr r11d, 4                 ; Shift b1[7:4] down to [3:0]
    and r11d, 0x0F              ; Mask 4 bits
    or  r9d, r11d               ; Combine into 6-bit index in R9
    mov r10b, [b64_table + r9]  ; LUT load -> R10B
    mov [rdi + 1], r10b         ; Store Base64 char 1 -> dst[1]

    ; char 3: ((b1 & 0x0F) << 2) | ((b2 >> 6) & 0x03)
    mov r9d, ebx                ; R9D = b1 (zeroes R9[63:32])
    and r9d, 0x0F               ; Isolate b1[3:0]
    shl r9d, 2                  ; Shift to bits [5:2]
    mov r11d, edx               ; R11D = b2
    shr r11d, 6                 ; Shift b2[7:6] down to [1:0]
    and r11d, 0x03              ; Mask 2 bits
    or  r9d, r11d               ; Combine into 6-bit index in R9
    mov r10b, [b64_table + r9]  ; LUT load -> R10B
    mov [rdi + 2], r10b         ; Store Base64 char 2 -> dst[2]

    ; char 4: b2 & 0x3F
    mov r9d, edx                ; R9D = b2 (zeroes R9[63:32])
    and r9d, 0x3F               ; Isolate b2[5:0] (6-bit index)
    mov r10b, [b64_table + r9]  ; LUT load -> R10B
    mov [rdi + 3], r10b         ; Store Base64 char 3 -> dst[3]

    ; Advance pointers
    add rsi, 3                  ; Advance input cursor +3 bytes
    add rdi, 4                  ; Advance output cursor +4 bytes
    sub rcx, 3                  ; Decrement remaining count -3
    add r8, 4                   ; Increment output byte count +4
    jmp .encode_loop            ; Next 3-byte block

.handle_tail:
    cmp rcx, 2                  ; Check if 2 leftover bytes (fuses with je)
    je .two_bytes_left
    cmp rcx, 1                  ; Check if 1 leftover byte (fuses with je)
    je .one_byte_left
    jmp .done_encoding          ; 0 leftover bytes (len % 3 == 0)

.two_bytes_left:
    ; 2 leftover bytes: produces 3 chars + '='
    movzx eax, byte [rsi]       ; EAX = b0 (zero-extended)
    movzx ebx, byte [rsi + 1]   ; EBX = b1 (zero-extended)

    ; char 1: (b0 >> 2) & 0x3F
    mov r9d, eax                ; R9D = b0 (zeroes R9[63:32])
    shr r9d, 2
    and r9d, 0x3F
    mov r10b, [b64_table + r9]  ; LUT lookup
    mov [rdi], r10b             ; Store dst[0]

    ; char 2: ((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0F)
    mov r9d, eax
    and r9d, 0x03
    shl r9d, 4
    mov r11d, ebx
    shr r11d, 4
    and r11d, 0x0F
    or  r9d, r11d
    mov r10b, [b64_table + r9]  ; LUT lookup
    mov [rdi + 1], r10b         ; Store dst[1]

    ; char 3: (b1 & 0x0F) << 2
    mov r9d, ebx
    and r9d, 0x0F
    shl r9d, 2
    mov r10b, [b64_table + r9]  ; LUT lookup
    mov [rdi + 2], r10b         ; Store dst[2]

    ; char 4: '=' padding
    mov byte [rdi + 3], '='     ; Pad 4th char with '=' (0x3D)

    add r8, 4                   ; out_len += 4
    jmp .done_encoding

.one_byte_left:
    ; 1 leftover byte: produces 2 chars + '=='
    movzx eax, byte [rsi]       ; EAX = b0 (zero-extended)

    ; char 1: (b0 >> 2) & 0x3F
    mov r9d, eax
    shr r9d, 2
    and r9d, 0x3F
    mov r10b, [b64_table + r9]  ; LUT lookup
    mov [rdi], r10b             ; Store dst[0]

    ; char 2: (b0 & 0x03) << 4
    mov r9d, eax
    and r9d, 0x03
    shl r9d, 4
    mov r10b, [b64_table + r9]  ; LUT lookup
    mov [rdi + 1], r10b         ; Store dst[1]

    ; padding: "=="
    mov byte [rdi + 2], '='     ; Pad dst[2] = '='
    mov byte [rdi + 3], '='     ; Pad dst[3] = '='

    add r8, 4                   ; out_len += 4

.done_encoding:
    mov [encoded_len], r8       ; Save total encoded length -> .bss[encoded_len]

    ; Write encoded output to stdout
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    lea rsi, [encoded_buf]      ; RSI = &encoded_buf[0]
    mov rdx, [encoded_len]      ; RDX = encoded byte count
    syscall                     ; Ring-3 -> Ring-0: writes Base64 string to stdout

    ; Print newline
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    lea rsi, [newline]          ; RSI = &newline (0x0A)
    mov rdx, 1                  ; RDX = 1 byte
    syscall                     ; Ring-3 -> Ring-0: writes '\n'

    ; Exit
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0: _exit(0)
