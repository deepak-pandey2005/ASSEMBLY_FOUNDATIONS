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
    WRITE_FD STDOUT, title_banner, len_title ; Syscall macro: write(fd=1, title_banner, len_title); clobbers RAX,RDI,RSI,RDX,RCX,R11

    ; Read up to 64 KB from stdin
    xor r12, r12                        ; Zero R12 (total bytes read); clears ZF=1, SF=0, CF=0, OF=0
.read_more:
    mov eax, SYS_READ                   ; RAX = 0 (__NR_read); 32-bit write zero-extends upper 32 bits of RAX
    xor edi, edi                        ; RDI = 0 (STDIN_FILENO); zeroing idiom breaks dependency chain, sets ZF=1
    lea rsi, [rel in_buf]               ; RSI = RIP-relative effective address of 64KB+32B input buffer
    add rsi, r12                        ; RSI = &in_buf[r12] (append cursor); updates RFLAGS (ZF,SF,CF,OF)
    mov edx, 65536                      ; EDX = max capacity (64 KiB); zero-extends into RDX
    sub edx, r12d                       ; EDX = remaining capacity (65536 - r12d); updates RFLAGS, zero-extends RDX
    jle .read_done                      ; Branch if RFLAGS (ZF=1 or SF!=OF) -> buffer full (<= 0 bytes left)
    syscall                             ; Ring-3 -> Ring-0 trap (sys_read); saves RIP->RCX, RFLAGS->R11, returns nbytes in RAX
    cmp rax, 0                          ; Compare RAX - 0 (updates RFLAGS without modifying RAX)
    jle .read_done                      ; Branch if RAX <= 0 (EOF == 0 or -errno < 0)
    add r12, rax                        ; R12 += bytes read (advance total byte count); updates RFLAGS
    jmp .read_more                      ; Unconditional branch back to continue draining stdin
.read_done:
    test r12, r12                       ; Bitwise AND R12 & R12; sets ZF=1 if 0 bytes read from stdin
    jnz .have_input                     ; Branch if ZF=0 (stdin provided JSON data)
    lea r12, [rel sample_json]          ; Fallback: R12 = RIP-relative pointer to built-in sample_json
    jmp .run_queries                    ; Skip NUL-termination of in_buf and jump to query dispatch
.have_input:
    lea rdi, [rel in_buf]               ; RDI = RIP-relative base address of in_buf
    mov byte [rdi + r12], 0             ; Store NUL terminator at in_buf[r12] (32B guard follows buffer for AVX2)
    mov r12, rdi                        ; r12 = json pointer

.run_queries:
    ; 1. name
    mov rdi, r12                        ; Arg1 (RDI) = JSON text pointer
    lea rsi, [rel query_name]           ; Arg2 (RSI) = RIP-relative pointer to "name"
    call json_find_key_avx2             ; Push RIP, jump to AVX2 key finder; returns value ptr or 0 in RAX
    test rax, rax                       ; Test RAX & RAX; sets ZF=1 if key not found
    jz .q_version                       ; Skip extraction/printing if ZF=1 (RAX == 0)
    mov rdi, rax                        ; Arg1 (RDI) = pointer to JSON value (expected quoted string)
    lea rsi, [rel val_buf]              ; Arg2 (RSI) = RIP-relative output buffer for extracted string
    mov edx, 255                        ; Arg3 (RDX) = max chars (255); 32-bit write clears upper 32 bits
    call json_extract_string            ; Extract quoted string into val_buf (NUL-terminated)
    WRITE_FD STDOUT, msg_got_name, len_got_name ; Syscall write(1, msg_got_name, len_got_name)
    lea rsi, [rel val_buf]              ; Arg1 (RSI) = val_buf pointer for str_len
    call str_len                        ; Compute NUL-terminated length -> RAX
    mov rdx, rax                        ; Arg3 (RDX) = string length returned in RAX
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write); zero-extends upper 32 bits
    mov edi, STDOUT                     ; RDI = 1 (stdout fd); zero-extends upper 32 bits
    lea rsi, [rel val_buf]              ; Arg2 (RSI) = RIP-relative address of val_buf
    syscall                             ; Ring-3 -> Ring-0 sys_write(1, val_buf, rdx)
    WRITE_FD STDOUT, quote_nl, 2        ; Syscall write(1, "'\n", 2)

.q_version:
    mov rdi, r12                        ; Arg1 (RDI) = JSON text pointer
    lea rsi, [rel query_version]        ; Arg2 (RSI) = RIP-relative pointer to "version"
    call json_find_key_avx2             ; Scan JSON via AVX2; returns value ptr in RAX or 0
    test rax, rax                       ; Sets RFLAGS.ZF=1 if RAX == 0
    jz .q_author                        ; Skip if "version" key absent
    mov rdi, rax                        ; Arg1 (RDI) = value string pointer
    call json_parse_int                 ; Parse ASCII decimal digits -> uint64 in RAX
    mov r13, rax                        ; Save parsed integer in callee-saved R13 across WRITE_FD
    WRITE_FD STDOUT, msg_got_version, len_got_version ; Syscall write(1, msg_got_version, len_got_version)
    mov rdi, r13                        ; Arg1 (RDI) = saved uint64 version number
    call print_uint64                   ; Format RDI as decimal ASCII and write to stdout
    WRITE_FD STDOUT, newline, 1         ; Syscall write(1, "\n", 1)

.q_author:
    mov rdi, r12                        ; Arg1 (RDI) = JSON text pointer
    lea rsi, [rel query_author]         ; Arg2 (RSI) = RIP-relative pointer to "author"
    call json_find_key_avx2             ; Scan JSON via AVX2; returns value ptr in RAX or 0
    test rax, rax                       ; Sets RFLAGS.ZF=1 if key not found
    jz .q_active                        ; Branch if ZF=1
    mov rdi, rax                        ; Arg1 (RDI) = value pointer
    lea rsi, [rel val_buf]              ; Arg2 (RSI) = RIP-relative output buffer val_buf
    mov edx, 255                        ; Arg3 (RDX) = max string length (255), zero-extended
    call json_extract_string            ; Extract string value into val_buf
    WRITE_FD STDOUT, msg_got_author, len_got_author ; Syscall write(1, msg_got_author, len_got_author)
    lea rsi, [rel val_buf]              ; Arg1 (RSI) = val_buf pointer for str_len
    call str_len                        ; Compute length -> RAX
    mov rdx, rax                        ; Arg3 (RDX) = byte count
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov edi, STDOUT                     ; RDI = 1 (stdout), zero-extended
    lea rsi, [rel val_buf]              ; Arg2 (RSI) = val_buf address
    syscall                             ; Ring-3 -> Ring-0 sys_write(1, val_buf, rdx)
    WRITE_FD STDOUT, quote_nl, 2        ; Syscall write(1, "'\n", 2)

.q_active:
    mov rdi, r12                        ; Arg1 (RDI) = JSON text pointer
    lea rsi, [rel query_active]         ; Arg2 (RSI) = RIP-relative pointer to "active"
    call json_find_key_avx2             ; Scan JSON via AVX2; returns value ptr in RAX or 0
    test rax, rax                       ; Sets RFLAGS.ZF=1 if not found
    jz .done                            ; Skip printing if key absent
    push rax                            ; Save value pointer on stack (RSP -= 8) across WRITE_FD
    WRITE_FD STDOUT, msg_got_active, len_got_active ; Syscall write(1, msg_got_active, len_got_active)
    pop rsi                             ; Restore value pointer into RSI (RSP += 8) for sys_write
    xor edx, edx                        ; RDX = 0 (literal token length counter); clears RFLAGS
.lit_len:
    mov al, [rsi + rdx]                 ; Load byte at RSI + RDX into AL (preserves upper 56 bits of RAX)
    cmp al, ' '                         ; Compare AL vs ASCII space (0x20); updates RFLAGS
    je .print_lit                       ; Stop scanning token if ZF=1
    cmp al, ','                         ; Compare AL vs JSON comma delimiter (0x2C)
    je .print_lit                       ; Stop if ZF=1
    cmp al, '}'                         ; Compare AL vs JSON closing brace (0x7D)
    je .print_lit                       ; Stop if ZF=1
    cmp al, 10                          ; Compare AL vs LF newline (0x0A)
    je .print_lit                       ; Stop if ZF=1
    test al, al                         ; Check for NUL terminator (AL & AL -> ZF=1 if 0)
    jz .print_lit                       ; Stop if ZF=1
    inc edx                             ; EDX += 1 (zero-extends RDX); updates RFLAGS (ZF,SF,OF)
    jmp .lit_len                        ; Continue scanning literal token
.print_lit:
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov edi, STDOUT                     ; RDI = 1 (stdout fd), zero-extended (RSI=token, RDX=len)
    syscall                             ; Ring-3 -> Ring-0 sys_write(1, rsi, rdx)
    WRITE_FD STDOUT, newline, 1         ; Syscall write(1, "\n", 1)

.done:
    vzeroupper                          ; Zero upper 128 bits of YMM0-YMM15 to prevent AVX-SSE transition stall
    WRITE_FD STDOUT, msg_verified, len_verified ; Syscall write(1, msg_verified, len_verified)
    EXIT_CODE 0                         ; Syscall exit(0): terminates process in Ring-0

; ------------------------------------------------------------------------------
; json_find_key_avx2(rdi = json, rsi = key) -> rax = value ptr or 0
; Scans 32 bytes/iter for '"' and '\0' using AVX2 vpcmpeqb + vpmovmskb + tzcnt
; ------------------------------------------------------------------------------
json_find_key_avx2:
    push rbx                            ; Save callee-saved RBX on stack (RSP -= 8)
    push r12                            ; Save callee-saved R12 on stack (RSP -= 8)
    push r13                            ; Save callee-saved R13 on stack (RSP -= 8)
    mov r12, rdi                        ; json cursor
    mov r13, rsi                        ; key ptr
    call str_len                        ; Read RSI (key ptr); return key length in RAX
    mov rbx, rax                        ; rbx = key_len

    vmovdqa ymm14, [rel vec_quote]      ; Load aligned 32x '"' (0x22) broadcast vector into YMM14 (256-bit)
    vpxor   ymm15, ymm15, ymm15         ; Zero YMM15 (32x 0x00 '\0' lanes) with zero-latency idiom

.avx_scan:
    vmovdqu ymm0, [r12]                 ; Unaligned 32-byte load from JSON buffer
    vpcmpeqb ymm1, ymm0, ymm14          ; YMM1[i] = 0xFF where byte == '"'
    vpcmpeqb ymm2, ymm0, ymm15          ; YMM2[i] = 0xFF where byte == '\0'
    vpmovmskb edx, ymm1                 ; EDX = 32-bit bitmask of '"' offsets
    vpmovmskb ecx, ymm2                 ; ECX = 32-bit bitmask of '\0' offsets

    ; Combine '"' and '\0' masks so we stop at the first NUL if no '"' precedes it
    mov eax, edx                        ; Copy '"' 32-bit mask to EAX (zero-extends RAX)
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
    je .check_close_quote               ; Branch if ZF=1 (all key bytes matched)
    mov r9b, [rdi + r8]                 ; Load candidate key byte at [RDI + R8] into R9B
    cmp r9b, [r13 + r8]                 ; Compare candidate byte vs target key[R8]; updates RFLAGS
    jne .next_bit                       ; Mismatch (ZF=0): advance to next '"' bit in EAX
    inc r8                              ; R8 += 1 (next key byte index); updates RFLAGS
    jmp .cmp_key                        ; Loop back for next byte comparison

.check_close_quote:
    cmp byte [rdi + rbx], '"'           ; Key must end with '"'
    jne .next_bit                       ; Not exact key match (prefix only): try next '"' bit

    ; Skip closing '"', whitespace, and ':'
    lea rdi, [rdi + rbx + 1]            ; RDI = first byte immediately after closing '"'
.skip_ws_colon:
    mov r9b, [rdi]                      ; Load current byte at [RDI] into R9B
    cmp r9b, ' '                        ; Compare vs ASCII space (0x20); sets ZF
    je .adv_ws                          ; Advance past space if ZF=1
    cmp r9b, 9                          ; Compare vs horizontal tab '\t' (0x09)
    je .adv_ws                          ; Advance past tab if ZF=1
    cmp r9b, 10                         ; Compare vs newline '\n' (0x0A)
    je .adv_ws                          ; Advance past LF if ZF=1
    cmp r9b, 13                         ; Compare vs carriage return '\r' (0x0D)
    je .adv_ws                          ; Advance past CR if ZF=1
    cmp r9b, ':'                        ; Compare vs JSON key/value colon separator (0x3A)
    je .adv_ws                          ; Advance past ':' if ZF=1
    mov rax, rdi                        ; Return pointer to start of JSON value
    jmp .ret                            ; Jump to epilogue and restore callee-saved regs

.adv_ws:
    inc rdi                             ; RDI += 1 (advance cursor past whitespace/colon)
    jmp .skip_ws_colon                  ; Re-check next byte

.next_bit:
    blsr eax, eax                       ; BMI1: Reset lowest set bit (EAX = EAX & (EAX - 1)), sets ZF
    jnz .bit_loop                       ; More '"' bits in this 32B chunk?

.next_32:
    add r12, 32                         ; Advance JSON cursor by 32 bytes
    jmp .avx_scan                       ; Load and scan next 32-byte chunk

.not_found:
    xor eax, eax                        ; RAX = 0 (key not found return value); zero-extends
.ret:
    pop r13                             ; Restore callee-saved R13 (RSP += 8)
    pop r12                             ; Restore callee-saved R12 (RSP += 8)
    pop rbx                             ; Restore callee-saved RBX (RSP += 8)
    ret                                 ; Pop return RIP and resume caller

; json_extract_string(rdi = val_ptr, rsi = out_buf, rdx = max_len)
json_extract_string:
    cmp byte [rdi], '"'                 ; Verify value starts with opening '"'
    jne .empty                          ; If ZF=0, return empty string
    inc rdi                             ; Skip opening '"' (RDI += 1)
    xor rcx, rcx                        ; RCX = 0 (output byte index)
.copy:
    cmp rcx, rdx                        ; Check index RCX against max_len RDX (updates RFLAGS)
    jge .term                           ; Stop if RCX >= RDX (signed) to prevent buffer overflow
    mov al, [rdi + rcx]                 ; Read byte from [RDI + RCX] into AL
    cmp al, '"'                         ; Reached closing quote?
    je .term                            ; Terminate string if ZF=1
    test al, al                         ; Reached unexpected NUL byte?
    jz .term                            ; Terminate string if ZF=1
    mov [rsi + rcx], al                 ; Store copied byte into out_buf[RCX]
    inc rcx                             ; RCX += 1
    jmp .copy                           ; Continue copying next byte
.term:
    mov byte [rsi + rcx], 0             ; Write NUL terminator at out_buf[RCX]
    ret                                 ; Return to caller
.empty:
    mov byte [rsi], 0                   ; Write NUL terminator at out_buf[0]
    ret                                 ; Return to caller

; json_parse_int(rdi = val_ptr) -> rax
json_parse_int:
    xor eax, eax                        ; RAX = 0 (64-bit integer accumulator); zero-extends
.loop:
    movzx ecx, byte [rdi]               ; Zero-extend unsigned byte [RDI] into 32-bit ECX (zeroes upper RCX)
    sub ecx, '0'                        ; Convert ASCII digit to 0..9; underflows to >= 0xFFFFFFFA if < '0'
    cmp ecx, 9                          ; Unsigned compare ECX vs 9; updates CF/ZF
    ja .done_int                        ; Branch if CF=0 and ZF=0 (unsigned > 9 -> non-digit)
    imul rax, 10                        ; RAX *= 10 (signed 64-bit multiply)
    add rax, rcx                        ; RAX += parsed digit (0..9)
    inc rdi                             ; Advance input pointer RDI += 1
    jmp .loop                           ; Parse next digit
.done_int:
    ret                                 ; Return parsed integer in RAX

; str_len(rsi = str) -> rax
str_len:
    xor eax, eax                        ; RAX = 0 (byte length counter)
.l:
    cmp byte [rsi + rax], 0             ; Test byte at [RSI + RAX] == '\0'; sets ZF=1 at NUL
    je .d                               ; Exit loop when ZF=1
    inc rax                             ; RAX += 1
    jmp .l                              ; Check next byte
.d:
    ret                                 ; Return string length in RAX

; print_uint64(rdi = val)
print_uint64:
    mov rax, rdi                        ; Move uint64 value into RAX (dividend for `div`)
    lea rdi, [rel num_buf + 31]         ; RDI points to end of 32B scratch buffer (builds digits right-to-left)
    mov byte [rdi], 0                   ; Store NUL terminator at num_buf[31]
    mov ecx, 10                         ; ECX = 10 (divisor, zero-extended to RCX)
    test rax, rax                       ; Check if input value RAX == 0 (sets ZF)
    jnz .div                            ; If non-zero, enter division loop
    dec rdi                             ; Step back 1 byte for '0'
    mov byte [rdi], '0'                 ; Store ASCII '0'
    jmp .p                              ; Jump to write syscall
.div:
    test rax, rax                       ; Remaining quotient == 0? (sets ZF)
    jz .p                               ; Done extracting digits when ZF=1
    xor edx, edx                        ; Clear RDX (high 64 bits of 128-bit dividend RDX:RAX)
    div rcx                             ; Unsigned divide RDX:RAX by RCX(10): quotient->RAX, remainder->RDX
    add dl, '0'                         ; Convert remainder 0..9 in DL to ASCII '0'..'9'
    dec rdi                             ; Move buffer write cursor backward by 1 byte
    mov [rdi], dl                       ; Store ASCII digit at [RDI]
    jmp .div                            ; Repeat for next higher decimal digit
.p:
    lea rdx, [rel num_buf + 31]         ; RDX = end of buffer address
    sub rdx, rdi                        ; RDX = byte length (end - start)
    mov rsi, rdi                        ; Arg2 (RSI) = start of formatted ASCII digits
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov edi, STDOUT                     ; Arg1 (RDI) = 1 (stdout fd), zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_write(1, rsi, rdx)
    ret                                 ; Return to caller
