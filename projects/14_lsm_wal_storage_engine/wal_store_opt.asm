; ==============================================================================
; projects/14_lsm_wal_storage_engine/wal_store_opt.asm
; Hardware CRC32C (SSE4.2) + AVX2 Zeroing Persistent WAL Storage Engine
; ==============================================================================
; Byte-by-Byte 64-Byte WAL Record Layout:
;   [0..3]  crc32c (4B hardware Castagnoli checksum over bytes 4..63)
;   [4..31] key[28] (null-padded)
;   [32..63] value[32] (null-padded)
;
; CPU EXECUTION & HARDWARE ACCELERATION DIAGRAM:
; +--------------------------------------------------------------------------+
; | PUT PATH (.do_put):                                                      |
; |   1) AVX2 Zeroing: 2 x vmovdqa ymm0 -> 64B rec_buf cleared in 2 stores   |
; |   2) Copy key[28] at +4, val[32] at +32                                  |
; |   3) SSE4.2 Hardware CRC32C (Castagnoli):                                |
; |      eax = 0xFFFFFFFF -> 7x crc32 rax, qword [rsi+k] + 1x crc32 eax, dw  |
; |      not eax -> rec_buf[0..3]                                            |
; |   4) Ring-3 -> Ring-0: SYS_OPEN(O_APPEND) -> SYS_WRITE(64B) -> SYS_FSYNC |
; +--------------------------------------------------------------------------+
;                                      |
; +--------------------------------------------------------------------------+
; | GET PATH (.do_get) - Reverse WAL Scan (Newest-First):                    |
; |   1) Build 32B padded key_vec -> ymm15                                   |
; |   2) SYS_READ(data.wal, 64KB) -> align rbx to 64B boundary               |
; |   3) Loop backward (sub rbx, 64):                                        |
; |      a) Verify SSE4.2 CRC32C == [rsi+rbx] (skip corrupt/partial records) |
; |      b) AVX2 Key Match: vmovdqu ymm0,[rdi] -> vpcmpeqb ymm0,ymm0,ymm15   |
; |         -> vpmovmskb edx, ymm0 -> and edx, 0x0FFFFFFF == 0x0FFFFFFF!     |
; |      c) First match from tail is newest value -> SYS_WRITE(STDOUT)       |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define SYS_FSYNC 74
%define O_RDWR    0x0002
%define O_CREAT   0x0040
%define O_APPEND  0x0400

section .data
    wal_file: db "data.wal", 0
    nl:       db 10
    msg_nf:   db "NOT_FOUND", 10

section .bss
    alignb 32
    rec_buf:  resb 64
    alignb 32
    key_vec:  resb 32
    scan_buf: resb 65536

section .text
global _start

_start:
    mov r12, [rsp]                      ; r12 = argc from Linux ELF stack top
    cmp r12, 3                          ; need: prog <put|get> <key> [val]
    jl .err
    mov r13, [rsp + 16]                 ; r13 = argv[1]
    mov eax, [r13]                      ; load 4 bytes (32-bit mov zero-extends rax)
    and eax, 0x00FFFFFF                 ; mask to 3-char command + NUL byte
    cmp eax, 0x00747570                 ; "put" in little-endian
    je .do_put
    cmp eax, 0x00746567                 ; "get" in little-endian
    je .do_get
    jmp .err

.do_put:
    cmp r12, 4                          ; put requires key + value (argc >= 4)
    jl .err
    vpxor ymm0, ymm0, ymm0              ; zero 256-bit ymm0
    vmovdqa [rel rec_buf], ymm0         ; zero bytes [0..31] (aligned 32B store)
    vmovdqa [rel rec_buf + 32], ymm0    ; zero bytes [32..63] (aligned 32B store)
    vzeroupper                          ; clear upper YMM lanes to avoid AVX-SSE stall

    mov rsi, [rsp + 24]                 ; rsi = argv[2] (key)
    lea rdi, [rel rec_buf + 4]          ; dest = key[28] slot
    xor ecx, ecx
.ck:
    cmp ecx, 27                         ; max 27 chars + NUL
    jge .ck_d
    mov al, [rsi + rcx]
    test al, al
    jz .ck_d
    mov [rdi + rcx], al
    inc ecx
    jmp .ck
.ck_d:
    mov rsi, [rsp + 32]                 ; rsi = argv[3] (value)
    lea rdi, [rel rec_buf + 32]         ; dest = value[32] slot
    xor ecx, ecx
.cv:
    cmp ecx, 31                         ; max 31 chars + NUL
    jge .cv_d
    mov al, [rsi + rcx]
    test al, al
    jz .cv_d
    mov [rdi + rcx], al
    inc ecx
    jmp .cv
.cv_d:
    ; Hardware SSE4.2 CRC32C over 60 bytes (7 x 8B + 4B)!
    lea rsi, [rel rec_buf + 4]          ; payload starts at offset 4
    mov eax, 0xFFFFFFFF                 ; initial CRC32C seed (zero-extends rax)
    crc32 rax, qword [rsi + 0]          ; hardware Castagnoli CRC32C on 8 bytes
    crc32 rax, qword [rsi + 8]
    crc32 rax, qword [rsi + 16]
    crc32 rax, qword [rsi + 24]
    crc32 rax, qword [rsi + 32]
    crc32 rax, qword [rsi + 40]
    crc32 rax, qword [rsi + 48]
    crc32 eax, dword [rsi + 56]         ; final 4 bytes (32-bit CRC32C)
    not eax                             ; final bitwise inversion
    mov [rel rec_buf], eax              ; store 4B checksum at rec_buf[0..3]

    mov eax, SYS_OPEN                   ; rax = 2 (__NR_open)
    lea rdi, [rel wal_file]
    mov esi, O_RDWR | O_CREAT | O_APPEND
    mov edx, 0644o
    syscall                             ; Ring-3 -> Ring-0
    test eax, eax                       ; SF=1 if open failed
    js .err
    mov r14d, eax                       ; r14 = wal fd (zero-extended)

    WRITE_FD r14d, rec_buf, 64          ; append 64B WAL record
    mov eax, SYS_FSYNC                  ; rax = 74 (__NR_fsync)
    mov edi, r14d                       ; flush kernel page cache to disk for durability
    syscall
    mov eax, SYS_CLOSE                  ; rax = 3 (__NR_close)
    mov edi, r14d
    syscall
    EXIT_CODE 0

.do_get:
    ; Build 28-byte padded key vector in key_vec[0..27]
    vpxor ymm0, ymm0, ymm0
    vmovdqa [rel key_vec], ymm0
    mov rsi, [rsp + 24]
    lea rdi, [rel key_vec]
    xor ecx, ecx
.pk:
    cmp ecx, 27
    jge .pk_d
    mov al, [rsi + rcx]
    test al, al
    jz .pk_d
    mov [rdi + rcx], al
    inc ecx
    jmp .pk
.pk_d:
    vmovdqa ymm15, [rel key_vec]

    mov eax, SYS_OPEN
    lea rdi, [rel wal_file]
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .not_found
    mov r14d, eax

    mov eax, SYS_READ
    mov edi, r14d
    lea rsi, [rel scan_buf]
    mov edx, 65536
    syscall
    mov r15, rax
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall

    ; Scan backward from last record -> first match is newest value!
    mov rbx, r15
    and rbx, ~63                        ; align to 64-byte record boundary
    lea rsi, [rel scan_buf]
.rev_scan:
    sub rbx, 64
    jl .not_found
    ; Verify hardware CRC32C integrity of record
    lea rdi, [rsi + rbx + 4]
    mov eax, 0xFFFFFFFF
    crc32 rax, qword [rdi + 0]
    crc32 rax, qword [rdi + 8]
    crc32 rax, qword [rdi + 16]
    crc32 rax, qword [rdi + 24]
    crc32 rax, qword [rdi + 32]
    crc32 rax, qword [rdi + 40]
    crc32 rax, qword [rdi + 48]
    crc32 eax, dword [rdi + 56]
    not eax
    cmp eax, [rsi + rbx]
    jne .rev_scan                       ; skip corrupt/partial record

    ; Compare 28-byte key using AVX2 vpcmpeqb + mask 0x0FFFFFFF
    vmovdqu ymm0, [rdi]                 ; unaligned 32B load of record[4..35]
    vpcmpeqb ymm0, ymm0, ymm15          ; bytewise equality mask against padded key_vec
    vpmovmskb edx, ymm0                 ; extract 32 MSBs into edx (zero-extended)
    and edx, 0x0FFFFFFF                 ; mask to lower 28 bytes (key[0..27])
    cmp edx, 0x0FFFFFFF                 ; all 28 bytes match? (sets ZF)
    jne .rev_scan

    vzeroupper                          ; clear upper YMM lanes before scalar/syscall work
    lea rsi, [rsi + rbx + 32]
    xor edx, edx
.vl:
    cmp edx, 32
    jge .vp
    cmp byte [rsi + rdx], 0
    je .vp
    inc edx
    jmp .vl
.vp:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, nl, 1
    EXIT_CODE 0

.not_found:
    vzeroupper
    WRITE_FD STDOUT, msg_nf, 10
.err:
    EXIT_CODE 1
