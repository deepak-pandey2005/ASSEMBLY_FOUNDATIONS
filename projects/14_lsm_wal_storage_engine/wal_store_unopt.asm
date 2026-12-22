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
    jl .err                             ; Branch if RFLAGS (SF != OF) -> fewer than 3 CLI args
    mov r13, [rsp + 16]                 ; argv[1] (rsp+0=argc, rsp+8=argv[0], rsp+16=argv[1])
    mov eax, [r13]                      ; 32-bit load zero-extends rax
    and eax, 0x00FFFFFF                 ; mask to 3 ASCII bytes + NUL (updates ZF/SF/PF, clears CF/OF)
    cmp eax, 0x00747570                 ; "put" (little-endian 'p','u','t',0)
    je .do_put                          ; Branch if ZF=1 (subcommand == "put")
    cmp eax, 0x00746567                 ; "get" (little-endian 'g','e','t',0)
    je .do_get                          ; Branch if ZF=1 (subcommand == "get")
    jmp .err                            ; Unknown subcommand -> exit(1)

.do_put:
    cmp r12, 4                          ; put requires value in argv[3]
    jl .err                             ; Branch if argc < 4 (SF != OF)
    lea rdi, [rel rec_buf]              ; zero 64-byte record buffer byte-by-byte
    xor eax, eax                        ; AL/EAX = 0 (fill byte for rep stosb); zero-extends RAX
    mov ecx, 64                         ; RCX = 64 bytes (zero-extended from 32-bit write)
    rep stosb                           ; memset(rec_buf, 0, 64): writes AL to [RDI++], RCX-- until 0

    ; Copy key (up to 27B at +4) and val (up to 32B at +32)
    mov rsi, [rsp + 24]                 ; RSI = argv[2] (key string pointer from ELF stack)
    lea rdi, [rel rec_buf + 4]          ; RDI = &rec_buf[4] (28-byte key slot inside 64B WAL record)
    xor ecx, ecx                        ; RCX = 0 (byte index into key); clears upper 32 bits
.ck:
    cmp ecx, 27                         ; Cap key copy at 27 chars (leaving byte 27 as NUL)
    jge .ck_d                           ; Branch if ECX >= 27 (signed)
    mov al, [rsi + rcx]                 ; Load byte argv[2][rcx] into AL
    test al, al                         ; Check for NUL terminator (AL & AL -> ZF=1 if 0)
    jz .ck_d                            ; Stop copying key if ZF=1
    mov [rdi + rcx], al                 ; Store byte into rec_buf[4 + rcx]
    inc ecx                             ; ECX += 1 (zero-extends RCX); updates RFLAGS
    jmp .ck                             ; Continue copying key
.ck_d:
    mov rsi, [rsp + 32]                 ; RSI = argv[3] (value string pointer from ELF stack)
    lea rdi, [rel rec_buf + 32]         ; RDI = &rec_buf[32] (32-byte value slot in 64B WAL record)
    xor ecx, ecx                        ; RCX = 0 (byte index into value)
.cv:
    cmp ecx, 31                         ; Cap value copy at 31 chars (preserving NUL at [63])
    jge .cv_d                           ; Branch if ECX >= 31 (signed)
    mov al, [rsi + rcx]                 ; Load byte argv[3][rcx] into AL
    test al, al                         ; Test for NUL terminator (updates ZF)
    jz .cv_d                            ; Exit loop if ZF=1
    mov [rdi + rcx], al                 ; Store byte into rec_buf[32 + rcx]
    inc ecx                             ; ECX += 1 (zero-extends RCX)
    jmp .cv                             ; Repeat for next value byte
.cv_d:
    ; Software byte-by-byte additive checksum over bytes [4..63]
    lea rsi, [rel rec_buf + 4]          ; RSI = RIP-relative start of checksummed payload (60 bytes)
    xor eax, eax                        ; eax = 32-bit sum accumulator
    xor ecx, ecx                        ; ecx = byte index (0..59)
.sum_l:
    movzx edx, byte [rsi + rcx]         ; zero-extend unsigned byte into 32-bit edx
    add eax, edx                        ; accumulate sum
    inc ecx                             ; Advance byte index (ECX += 1, zero-extends RCX)
    cmp ecx, 60                         ; Compare index vs 60 payload bytes (updates RFLAGS)
    jl .sum_l                           ; Loop while ECX < 60
    mov [rel rec_buf], eax              ; store checksum at rec_buf[0..3]

    mov eax, SYS_OPEN                   ; Ring-3 -> Ring-0: open(data.wal, O_RDWR|O_CREAT|O_APPEND, 0644)
    lea rdi, [rel wal_file]             ; Arg1 (RDI) = RIP-relative pointer to "data.wal"
    mov esi, O_RDWR | O_CREAT | O_APPEND ; Arg2 (RSI) = flags (0x0442), zero-extended
    mov edx, 0644o                      ; Arg3 (RDX) = octal file mode 0644 (420), zero-extended
    syscall                             ; Trap Ring-3 -> Ring-0; returns fd or -errno in RAX
    test eax, eax                       ; SF=1 if fd < 0
    js .err                             ; Branch if SF=1 (open failed)
    mov r14d, eax                       ; r14 = fd (zero-extended)

    WRITE_FD r14d, rec_buf, 64          ; append 64B record
    mov eax, SYS_FSYNC                  ; flush page cache to stable storage
    mov edi, r14d                       ; Arg1 (RDI) = WAL file descriptor (zero-extended)
    syscall                             ; Ring-3 -> Ring-0 sys_fsync(fd): commit dirty pages to disk
    mov eax, SYS_CLOSE                  ; RAX = 3 (__NR_close), zero-extended
    mov edi, r14d                       ; Arg1 (RDI) = WAL file descriptor
    syscall                             ; Ring-3 -> Ring-0 sys_close(fd)
    EXIT_CODE 0                         ; Syscall exit(0): terminate cleanly

.do_get:
    mov eax, SYS_OPEN                   ; RAX = 2 (__NR_open), zero-extended
    lea rdi, [rel wal_file]             ; Arg1 (RDI) = RIP-relative pointer to "data.wal"
    xor esi, esi                        ; Arg2 (RSI) = 0 (O_RDONLY)
    xor edx, edx                        ; Arg3 (RDX) = 0 (mode unused for read-only open)
    syscall                             ; Ring-3 -> Ring-0 sys_open("data.wal", O_RDONLY, 0)
    test eax, eax                       ; Check fd in EAX (sets SF=1 if < 0)
    js .not_found                       ; If WAL file missing/unreadable, report NOT_FOUND
    mov r14d, eax                       ; Save open WAL fd in callee-saved R14 (zero-extended)

    mov eax, SYS_READ                   ; RAX = 0 (__NR_read), zero-extended
    mov edi, r14d                       ; Arg1 (RDI) = WAL fd
    lea rsi, [rel scan_buf]             ; Arg2 (RSI) = RIP-relative 64 KiB scan buffer
    mov edx, 65536                      ; Arg3 (RDX) = max read size (65536 bytes)
    syscall                             ; Ring-3 -> Ring-0 sys_read; returns total WAL bytes in RAX
    mov r15, rax                        ; bytes read
    mov eax, SYS_CLOSE                  ; RAX = 3 (__NR_close), zero-extended
    mov edi, r14d                       ; Arg1 (RDI) = WAL fd
    syscall                             ; Ring-3 -> Ring-0 sys_close(fd)

    ; Scan records forward; last matching record wins (WAL semantics)
    lea rsi, [rel scan_buf]             ; RSI = base pointer to WAL records in memory
    xor rbx, rbx                        ; offset
    xor r8, r8                          ; best value ptr
    mov r9, [rsp + 24]                  ; target key
.scan:
    lea rax, [rbx + 64]                 ; RAX = end offset of current 64B record (rbx + 64)
    cmp rax, r15                        ; Verify full 64B record lies within bytes read (R15)
    jg .done_scan                       ; Stop scanning if RAX > R15 (partial/end of WAL)
    lea rdi, [rsi + rbx + 4]            ; RDI = &scan_buf[rbx + 4] (key field of current record)
    xor ecx, ecx                        ; RCX = 0 (key character index)
.cmp_k:
    mov al, [rdi + rcx]                 ; Load record key byte at [RDI + RCX] into AL
    cmp al, [r9 + rcx]                  ; Compare record key byte vs target key[RCX]; updates RFLAGS
    jne .next_rec                       ; Mismatch (ZF=0): skip to next 64B WAL record
    test al, al                         ; Both bytes equal and NUL? (sets ZF=1 if '\0')
    jz .matched                         ; Full key match if ZF=1
    inc ecx                             ; Advance key byte index (ECX += 1)
    cmp ecx, 28                         ; Check against 28-byte max key field width
    jl .cmp_k                           ; Continue comparing while ECX < 28
.matched:
    lea r8, [rsi + rbx + 32]            ; Record matched: R8 = &scan_buf[rbx + 32] (overwrites prior match)
.next_rec:
    add rbx, 64                         ; Advance record offset RBX += 64 bytes (updates RFLAGS)
    jmp .scan                           ; Scan next WAL record

.done_scan:
    test r8, r8                         ; Did any record match? (ZF=1 if R8 == 0)
    jz .not_found                       ; If ZF=1, print NOT_FOUND and exit(1)
    mov rsi, r8                         ; RSI = pointer to winning value string (arg2 for sys_write)
    xor edx, edx                        ; RDX = 0 (value string length counter)
.vl:
    cmp byte [rsi + rdx], 0             ; Test value[RDX] == '\0' (sets ZF)
    je .vp                              ; Exit length loop when ZF=1
    inc edx                             ; RDX += 1 (zero-extends upper 32 bits)
    jmp .vl                             ; Scan next byte
.vp:
    mov eax, SYS_WRITE                  ; RAX = 1 (__NR_write), zero-extended
    mov edi, STDOUT                     ; Arg1 (RDI) = 1 (stdout fd), zero-extended
    syscall                             ; Ring-3 -> Ring-0 sys_write(1, r8, rdx)
    WRITE_FD STDOUT, nl, 1              ; Syscall write(1, "\n", 1)
    EXIT_CODE 0                         ; Syscall exit(0)

.not_found:
    WRITE_FD STDOUT, msg_nf, 10         ; Syscall write(1, "NOT_FOUND\n", 10)
.err:
    EXIT_CODE 1                         ; Syscall exit(1)
