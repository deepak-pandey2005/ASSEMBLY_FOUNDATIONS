; ==============================================================================
; projects/14_lsm_wal_storage_engine/wal_store_unopt.asm
; Unoptimized Baseline: Append-only WAL Key-Value Engine with Software Checksum
; Usage: ./wal_store_unopt <put k v | get k>
; ==============================================================================
;
; CPU EXECUTION & WAL STORAGE FLOW DIAGRAM:
; +--------------------------------------------------------------------------+
; | 64-BYTE WAL RECORD: [0..3: sum32] [4..31: key[28]] [32..63: value[32]]   |
; +--------------------------------------------------------------------------+
; | PUT PATH (.do_put):                                                      |
; |   rep stosb (64B zero) -> copy key & val -> 60-iter scalar byte-sum loop |
; |   -> SYS_OPEN(O_APPEND) -> SYS_WRITE(64B) -> SYS_FSYNC(74) -> SYS_CLOSE  |
; +--------------------------------------------------------------------------+
; | GET PATH (.do_get) - Forward Scan (Last-Writer-Wins):                    |
; |   SYS_OPEN -> SYS_READ(65536B) -> scan rbx = 0, 64, 128...               |
; |   byte-by-byte key compare -> update r8 = &val on match -> SYS_WRITE     |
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
    rec_buf:  resb 64
    scan_buf: resb 65536

section .text
global _start

_start:
    mov r12, [rsp]                      ; r12 = argc from Linux ELF stack top
    cmp r12, 3                          ; need: prog <put|get> <key> [val]
    jl .err
    mov r13, [rsp + 16]                 ; argv[1]
    mov eax, [r13]                      ; 32-bit load zero-extends rax
    and eax, 0x00FFFFFF                 ; mask to 3 ASCII bytes + NUL
    cmp eax, 0x00747570                 ; "put"
    je .do_put
    cmp eax, 0x00746567                 ; "get"
    je .do_get
    jmp .err

.do_put:
    cmp r12, 4                          ; put requires value in argv[3]
    jl .err
    lea rdi, [rel rec_buf]              ; zero 64-byte record buffer byte-by-byte
    xor eax, eax
    mov ecx, 64
    rep stosb                           ; memset(rec_buf, 0, 64)

    ; Copy key (up to 27B at +4) and val (up to 32B at +32)
    mov rsi, [rsp + 24]
    lea rdi, [rel rec_buf + 4]
    xor ecx, ecx
.ck:
    cmp ecx, 27
    jge .ck_d
    mov al, [rsi + rcx]
    test al, al
    jz .ck_d
    mov [rdi + rcx], al
    inc ecx
    jmp .ck
.ck_d:
    mov rsi, [rsp + 32]
    lea rdi, [rel rec_buf + 32]
    xor ecx, ecx
.cv:
    cmp ecx, 31
    jge .cv_d
    mov al, [rsi + rcx]
    test al, al
    jz .cv_d
    mov [rdi + rcx], al
    inc ecx
    jmp .cv
.cv_d:
    ; Software byte-by-byte additive checksum over bytes [4..63]
    lea rsi, [rel rec_buf + 4]
    xor eax, eax                        ; eax = 32-bit sum accumulator
    xor ecx, ecx                        ; ecx = byte index (0..59)
.sum_l:
    movzx edx, byte [rsi + rcx]         ; zero-extend unsigned byte into 32-bit edx
    add eax, edx                        ; accumulate sum
    inc ecx
    cmp ecx, 60
    jl .sum_l
    mov [rel rec_buf], eax              ; store checksum at rec_buf[0..3]

    mov eax, SYS_OPEN                   ; Ring-3 -> Ring-0: open(data.wal, O_RDWR|O_CREAT|O_APPEND, 0644)
    lea rdi, [rel wal_file]
    mov esi, O_RDWR | O_CREAT | O_APPEND
    mov edx, 0644o
    syscall
    test eax, eax                       ; SF=1 if fd < 0
    js .err
    mov r14d, eax                       ; r14 = fd (zero-extended)

    WRITE_FD r14d, rec_buf, 64          ; append 64B record
    mov eax, SYS_FSYNC                  ; flush page cache to stable storage
    mov edi, r14d
    syscall
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall
    EXIT_CODE 0

.do_get:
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
    mov r15, rax                        ; bytes read
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall

    ; Scan records forward; last matching record wins (WAL semantics)
    lea rsi, [rel scan_buf]
    xor rbx, rbx                        ; offset
    xor r8, r8                          ; best value ptr
    mov r9, [rsp + 24]                  ; target key
.scan:
    lea rax, [rbx + 64]
    cmp rax, r15
    jg .done_scan
    lea rdi, [rsi + rbx + 4]
    xor ecx, ecx
.cmp_k:
    mov al, [rdi + rcx]
    cmp al, [r9 + rcx]
    jne .next_rec
    test al, al
    jz .matched
    inc ecx
    cmp ecx, 28
    jl .cmp_k
.matched:
    lea r8, [rsi + rbx + 32]
.next_rec:
    add rbx, 64
    jmp .scan

.done_scan:
    test r8, r8
    jz .not_found
    mov rsi, r8
    xor edx, edx
.vl:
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
    WRITE_FD STDOUT, msg_nf, 10
.err:
    EXIT_CODE 1
