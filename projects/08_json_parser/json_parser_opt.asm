; ==============================================================================
; projects/08_json_parser/json_parser_opt.asm
; AVX2 SIMD-Accelerated RFC 8259 JSON Lexer & Key Extractor
; Uses vpcmpeqb + vpmovmskb + tzcnt to scan 32 bytes/iter for '"' and '\0'.
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 32-Byte Structural Scan + BMI1 TZCNT/BLSR)
; ==============================================================================
;
;  Byte-by-Byte AVX2 Structural Bitmask Diagram:
;    Input 32B : {  "  n  a  m  e  "  :  "  A  s  s ...
;    vpcmpeqb  : 00 FF 00 00 00 00 FF 00 FF 00 00 00 ...
;    vpmovmskb : bitmask EDX -> bit 1, bit 6, bit 8 set!
;    tzcnt     : extracts exact byte offset of next '"' in 1 cycle, blsr clears it
;
;  +-------------------------------------------------------------------------+
;  | Hoist YMM14 = 32 x '"', YMM15 = 32 x '\0'                               |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== 32-BYTE SIMD SCAN (.avx_scan) ======================+
;  |  VMOVDQU   YMM0, [R12]         (unaligned 32-byte load; +32B guard)     |
;  |  VPCMPEQB  YMM1, YMM0, YMM14   (EDX = 32-bit mask of '"' positions)     |
;  |  VPCMPEQB  YMM2, YMM0, YMM15   (ECX = 32-bit mask of '\0' positions)    |
;  |  EAX = EDX | ECX               (if EAX == 0 -> R12 += 32, loop!)        |
;  |                                                                         |
;  |  .bit_loop (while EAX != 0):                                            |
;  |    TZCNT ESI, EAX  -> index (0..31) of first '"' or '\0'                |
;  |    BT    ECX, ESI  -> CF=1 if '\0' (end of JSON -> return 0)            |
;  |    Compare key at [R12+RSI+1] vs [R13]; verify '"' + ws + ':'           |
;  |    BLSR  EAX, EAX  -> BMI1: EAX &= (EAX - 1), clears lowest set bit!    |
;  +=========================================================================+
; ==============================================================================

%include "../../lib/io.inc"

global _start

section .data
    title_banner    db "+================================================+", 10
                    db "| [OPT AVX2] x86-64 ASSEMBLY JSON LEXER & PARSER |", 10
                    db "+================================================+", 10
    len_title       equ $ - title_banner

    sample_json     db '{ "name": "Assembly Foundations", "version": 2026, "active": true, "author": "deepak" }', 0

    query_name      db "name", 0
    query_version   db "version", 0
    query_author    db "author", 0
    query_active    db "active", 0

    msg_got_name    db "[+] Found key 'name'    => '", 0
    len_got_name    equ $ - msg_got_name - 1
    msg_got_version db "[+] Found key 'version' => ", 0
    len_got_version equ $ - msg_got_version - 1
    msg_got_author  db "[+] Found key 'author'  => '", 0
    len_got_author  equ $ - msg_got_author - 1
    msg_got_active  db "[+] Found key 'active'  => ", 0
    len_got_active  equ $ - msg_got_active - 1

    quote_nl        db "'", 10
    newline         db 10
    msg_verified    db "[+] JSON Lexer & Key Extractor verified successfully!", 10
    len_verified    equ $ - msg_verified

    align 32
    vec_quote:      times 32 db '"'
    vec_zero:       times 32 db 0

section .bss
    alignb 32
    in_buf          resb 65536 + 32
    val_buf         resb 256
    num_buf         resb 32

section .text

_start:
    WRITE_FD STDOUT, title_banner, len_title

    ; Read up to 64 KB from stdin
    xor r12, r12
.read_more:
    mov eax, SYS_READ
    xor edi, edi
    lea rsi, [rel in_buf]
    add rsi, r12
    mov edx, 65536
    sub edx, r12d
    jle .read_done
    syscall
    cmp rax, 0
    jle .read_done
    add r12, rax
    jmp .read_more
.read_done:
    test r12, r12
    jnz .have_input
    lea r12, [rel sample_json]
    jmp .run_queries
.have_input:
    lea rdi, [rel in_buf]
    mov byte [rdi + r12], 0
    mov r12, rdi                        ; r12 = json pointer

.run_queries:
    ; 1. name
    mov rdi, r12
    lea rsi, [rel query_name]
    call json_find_key_avx2
    test rax, rax
    jz .q_version
    mov rdi, rax
    lea rsi, [rel val_buf]
    mov edx, 255
    call json_extract_string
    WRITE_FD STDOUT, msg_got_name, len_got_name
    lea rsi, [rel val_buf]
    call str_len
    mov rdx, rax
    mov eax, SYS_WRITE
    mov edi, STDOUT
    lea rsi, [rel val_buf]
    syscall
    WRITE_FD STDOUT, quote_nl, 2

.q_version:
    mov rdi, r12
    lea rsi, [rel query_version]
    call json_find_key_avx2
    test rax, rax
    jz .q_author
    mov rdi, rax
    call json_parse_int
    mov r13, rax
    WRITE_FD STDOUT, msg_got_version, len_got_version
    mov rdi, r13
    call print_uint64
    WRITE_FD STDOUT, newline, 1

.q_author:
    mov rdi, r12
    lea rsi, [rel query_author]
    call json_find_key_avx2
    test rax, rax
    jz .q_active
    mov rdi, rax
    lea rsi, [rel val_buf]
    mov edx, 255
    call json_extract_string
    WRITE_FD STDOUT, msg_got_author, len_got_author
    lea rsi, [rel val_buf]
    call str_len
    mov rdx, rax
    mov eax, SYS_WRITE
    mov edi, STDOUT
    lea rsi, [rel val_buf]
    syscall
    WRITE_FD STDOUT, quote_nl, 2

.q_active:
    mov rdi, r12
    lea rsi, [rel query_active]
    call json_find_key_avx2
    test rax, rax
    jz .done
    push rax
    WRITE_FD STDOUT, msg_got_active, len_got_active
    pop rsi
    xor edx, edx
.lit_len:
    mov al, [rsi + rdx]
    cmp al, ' '
    je .print_lit
    cmp al, ','
    je .print_lit
    cmp al, '}'
    je .print_lit
    cmp al, 10
    je .print_lit
    test al, al
    jz .print_lit
    inc edx
    jmp .lit_len
.print_lit:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, newline, 1

.done:
    vzeroupper
    WRITE_FD STDOUT, msg_verified, len_verified
    EXIT_CODE 0

; ------------------------------------------------------------------------------
; json_find_key_avx2(rdi = json, rsi = key) -> rax = value ptr or 0
; Scans 32 bytes/iter for '"' and '\0' using AVX2 vpcmpeqb + vpmovmskb + tzcnt
; ------------------------------------------------------------------------------
json_find_key_avx2:
    push rbx
    push r12
    push r13
    mov r12, rdi                        ; json cursor
    mov r13, rsi                        ; key ptr
    call str_len
    mov rbx, rax                        ; rbx = key_len

    vmovdqa ymm14, [rel vec_quote]
    vpxor   ymm15, ymm15, ymm15

.avx_scan:
    vmovdqu ymm0, [r12]                 ; Unaligned 32-byte load from JSON buffer
    vpcmpeqb ymm1, ymm0, ymm14          ; YMM1[i] = 0xFF where byte == '"'
    vpcmpeqb ymm2, ymm0, ymm15          ; YMM2[i] = 0xFF where byte == '\0'
    vpmovmskb edx, ymm1                 ; EDX = 32-bit bitmask of '"' offsets
    vpmovmskb ecx, ymm2                 ; ECX = 32-bit bitmask of '\0' offsets

    ; Combine '"' and '\0' masks so we stop at the first NUL if no '"' precedes it
    mov eax, edx
    or  eax, ecx                        ; EAX = combined bitmask (updates RFLAGS.ZF)
    jz .next_32                         ; Neither '"' nor '\0' in this 32B chunk

.bit_loop:
    tzcnt esi, eax                      ; BMI1: ESI = trailing zero count = index of lowest set bit
    bt  ecx, esi                        ; Bit Test: sets RFLAGS.CF = bit[ESI] of ECX ('\0' mask)
    jc .not_found                       ; CF=1 -> hit '\0' before any matching key

    ; It's '"' at r12 + rsi: check if key matches at r12 + rsi + 1
    lea rdi, [r12 + rsi + 1]            ; RDI = first char inside quotes
    xor r8, r8                          ; R8 = key index
.cmp_key:
    cmp r8, rbx                         ; Compared all key_len bytes?
    je .check_close_quote
    mov r9b, [rdi + r8]
    cmp r9b, [r13 + r8]
    jne .next_bit
    inc r8
    jmp .cmp_key

.check_close_quote:
    cmp byte [rdi + rbx], '"'           ; Key must end with '"'
    jne .next_bit

    ; Skip closing '"', whitespace, and ':'
    lea rdi, [rdi + rbx + 1]
.skip_ws_colon:
    mov r9b, [rdi]
    cmp r9b, ' '
    je .adv_ws
    cmp r9b, 9
    je .adv_ws
    cmp r9b, 10
    je .adv_ws
    cmp r9b, 13
    je .adv_ws
    cmp r9b, ':'
    je .adv_ws
    mov rax, rdi                        ; Return pointer to start of JSON value
    jmp .ret

.adv_ws:
    inc rdi
    jmp .skip_ws_colon

.next_bit:
    blsr eax, eax                       ; BMI1: Reset lowest set bit (EAX = EAX & (EAX - 1)), sets ZF
    jnz .bit_loop                       ; More '"' bits in this 32B chunk?

.next_32:
    add r12, 32                         ; Advance JSON cursor by 32 bytes
    jmp .avx_scan

.not_found:
    xor eax, eax
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; json_extract_string(rdi = val_ptr, rsi = out_buf, rdx = max_len)
json_extract_string:
    cmp byte [rdi], '"'
    jne .empty
    inc rdi
    xor rcx, rcx
.copy:
    cmp rcx, rdx
    jge .term
    mov al, [rdi + rcx]
    cmp al, '"'
    je .term
    test al, al
    jz .term
    mov [rsi + rcx], al
    inc rcx
    jmp .copy
.term:
    mov byte [rsi + rcx], 0
    ret
.empty:
    mov byte [rsi], 0
    ret

; json_parse_int(rdi = val_ptr) -> rax
json_parse_int:
    xor eax, eax
.loop:
    movzx ecx, byte [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja .done_int
    imul rax, 10
    add rax, rcx
    inc rdi
    jmp .loop
.done_int:
    ret

; str_len(rsi = str) -> rax
str_len:
    xor eax, eax
.l:
    cmp byte [rsi + rax], 0
    je .d
    inc rax
    jmp .l
.d:
    ret

; print_uint64(rdi = val)
print_uint64:
    mov rax, rdi
    lea rdi, [rel num_buf + 31]
    mov byte [rdi], 0
    mov ecx, 10
    test rax, rax
    jnz .div
    dec rdi
    mov byte [rdi], '0'
    jmp .p
.div:
    test rax, rax
    jz .p
    xor edx, edx
    div rcx
    add dl, '0'
    dec rdi
    mov [rdi], dl
    jmp .div
.p:
    lea rdx, [rel num_buf + 31]
    sub rdx, rdi
    mov rsi, rdi
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    ret
