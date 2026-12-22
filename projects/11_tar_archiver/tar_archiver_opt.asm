; ==============================================================================
; projects/11_tar_archiver/tar_archiver_opt.asm
; Optimized POSIX ustar tar Archiver & Extractor:
;   - AVX2 vpsadbw (16x32B sum-of-bytes) for 512B header checksum
;   - 64 KB block-aligned I/O buffer (128x fewer read/write syscalls)
;   - Full GNU tar interop: create / list / extract
; ==============================================================================
;
; CPU EXECUTION & DATAFLOW DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. CLI DISPATCH (4-byte packed ASCII comparison via 32-bit EAX)          |
; |    [rsp]=argc -> r12 | [rsp+16]=argv[1] -> r13 | [rsp+24]=argv[2] -> r14 |
; |    eax = [r13] -> cmp 0x61657263 ("crea") / 0x7473696C ("list") / "extr" |
; +--------------------------------------------------------------------------+
;                                      |
;          +---------------------------+---------------------------+
;          v                           v                           v
; +-------------------+     +---------------------+     +--------------------+
; | .cmd_create       |     | .cmd_list           |     | .cmd_extract       |
; | SYS_FSTAT(5)      |     | SYS_READ 512B hdr   |     | SYS_READ 512B hdr  |
; | AVX2 zero 512B hdr|     | parse_octal(size)   |     | parse_octal(size)  |
; | avx2_tar_checksum |     | align 512B, skip    |     | SYS_OPEN out_fd    |
; | 64KB chunk loop   |     | via 64KB SYS_READ   |     | 64KB copy + trim   |
; +-------------------+     +---------------------+     +--------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | AVX2 HEADER CHECKSUM (avx2_tar_checksum):                                |
; |   16 x 32-byte aligned loads (vmovdqa ymm2, [rsi])                       |
; |   vpsadbw ymm2, ymm2, ymm0 (ymm0=0) -> 4 x uint64 partial byte sums!     |
; |   vpaddq  ymm1, ymm1, ymm2 -> accumulate 64-bit lanes                    |
; |   vextracti128 + vpaddq + pshufd(0x4E) + vpaddq -> horizontal sum -> rax |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define SYS_FSTAT 5
%define O_RDONLY  0
%define O_CREAT_W 577                   ; O_WRONLY | O_CREAT | O_TRUNC
%define STAT_SZ   144
%define STAT_SIZE_OFF 48
%define STAT_MTIME_OFF 88

section .data
    magic_ustar: db "ustar", 0, "00"
    nl:          db 10
    msg_ok:      db "[+] [OPT AVX2 tar] Operation complete.", 10
    len_ok:      equ $ - msg_ok

section .bss
    alignb 32
    hdr_blk:  resb 512
    alignb 32
    io_buf:   resb 65536
    stat_buf: resb STAT_SZ

section .text
global _start

_start:
    mov r12, [rsp]                      ; r12 = argc from Linux ELF stack top
    cmp r12, 3                          ; need at least: prog <cmd> <archive.tar>
    jl .err                             ; updates RFLAGS (SF != OF)
    mov r13, [rsp + 16]                 ; r13 = argv[1] (command string)
    mov r14, [rsp + 24]                 ; r14 = argv[2] (archive.tar path)

    ; Fast 4-byte packed ASCII dispatch (32-bit load zero-extends rax)
    mov eax, [r13]                      ; load first 4 chars of command in little-endian
    cmp eax, 0x61657263                 ; "crea" -> create
    je .cmd_create
    cmp eax, 0x7473696C                 ; "list"
    je .cmd_list
    cmp eax, 0x72747865                 ; "extr" -> extract
    je .cmd_extract
    jmp .err

.cmd_create:
    cmp r12, 4                          ; create requires >= 1 input file (argc >= 4)
    jl .err
    mov eax, SYS_OPEN                   ; rax = 2 (__NR_open, zero-extended)
    mov rdi, r14                        ; rdi = archive.tar path
    mov esi, O_CREAT_W                  ; rsi = O_WRONLY|O_CREAT|O_TRUNC (577)
    mov edx, 0644o                      ; rdx = mode 0644 (octal)
    syscall                             ; Ring-3 -> Ring-0; returns fd or -errno
    test eax, eax                       ; SF=1 if fd < 0
    js .err
    mov r15d, eax                       ; r15 = archive fd (32-bit write zero-extends r15)

    mov rbp, 3                          ; rbp = argv index starting at argv[3]
.file_loop:
    cmp rbp, r12                        ; rbp >= argc?
    jge .write_eof                      ; all input files archived -> emit 1024B EOF

    mov rbx, [rsp + rbp*8 + 8]          ; rbx = argv[rbp] (note: +8 skips argc at [rsp])
    mov eax, SYS_OPEN                   ; open input file read-only
    mov rdi, rbx                        ; rdi = input filename
    xor esi, esi                        ; rsi = O_RDONLY (0)
    xor edx, edx                        ; rdx = 0
    syscall
    test eax, eax                       ; skip file if open failed
    js .next_file
    push rax                            ; [rsp] = in_fd (saved on stack)

    mov eax, SYS_FSTAT                  ; rax = 5 (__NR_fstat)
    mov rdi, [rsp]                      ; rdi = in_fd
    lea rsi, [rel stat_buf]             ; rsi = &struct stat (144 bytes)
    syscall                             ; kernel populates file size and mtime

    ; Zero 512-byte ustar header with AVX2 (16 x 32-byte aligned stores)
    vpxor ymm0, ymm0, ymm0              ; ymm0 = 256 bits of zero
    lea rdi, [rel hdr_blk]              ; 32-byte aligned header buffer
    mov ecx, 16                         ; 16 * 32 = 512 bytes
.zh:
    vmovdqa [rdi], ymm0                 ; aligned 256-bit store
    add rdi, 32                         ; advance 32 bytes
    dec ecx                             ; loop counter-- (updates ZF)
    jnz .zh
    vzeroupper                          ; clear upper YMM lanes to avoid AVX-SSE penalty

    ; Copy filename (up to 99B) into hdr_blk[0..99]
    lea rdi, [rel hdr_blk]
    mov rsi, rbx
    xor ecx, ecx
.cn:
    cmp ecx, 99
    jge .cn_d
    mov al, [rsi + rcx]
    test al, al
    jz .cn_d
    mov [rdi + rcx], al
    inc ecx
    jmp .cn
.cn_d:
    ; Populate POSIX ustar octal metadata fields
    lea rdi, [rel hdr_blk + 100]        ; mode[8]
    mov esi, 8
    mov eax, 0644o
    call write_octal

    lea rdi, [rel hdr_blk + 108]        ; uid[8]
    mov esi, 8
    xor eax, eax
    call write_octal

    lea rdi, [rel hdr_blk + 116]        ; gid[8]
    mov esi, 8
    xor eax, eax
    call write_octal

    lea rdi, [rel hdr_blk + 124]        ; size[12]
    mov esi, 12
    mov rax, [rel stat_buf + STAT_SIZE_OFF]
    call write_octal

    lea rdi, [rel hdr_blk + 136]        ; mtime[12]
    mov esi, 12
    mov rax, [rel stat_buf + STAT_MTIME_OFF]
    call write_octal

    ; Fill chksum[148..155] with 8 ASCII spaces (' ' = 0x20), set typeflag='0', "ustar\0"+"00"
    mov rax, 0x2020202020202020         ; 8 packed space bytes in 64-bit store
    mov [rel hdr_blk + 148], rax
    mov byte [rel hdr_blk + 156], '0'   ; typeflag = regular file
    mov rax, [rel magic_ustar]          ; 8 bytes: "ustar\0" + "00"
    mov [rel hdr_blk + 257], rax        ; writes magic[6] + version[2] in one 64-bit store

    ; Compute 512-byte unsigned byte sum using AVX2 vpsadbw
    lea rsi, [rel hdr_blk]
    call avx2_tar_checksum              ; returns 512-byte sum in rax
    lea rdi, [rel hdr_blk + 148]
    mov esi, 7                          ; 6 octal digits + NUL
    call write_octal
    mov byte [rel hdr_blk + 155], ' '   ; trailing space per ustar spec

    WRITE_FD r15d, hdr_blk, 512         ; emit 512B header block to archive

    ; Stream file in 64 KB chunks, padding final chunk to 512-byte boundary
.copy_data:
    mov eax, SYS_READ                   ; rax = 0 (__NR_read)
    mov rdi, [rsp]                      ; rdi = in_fd
    lea rsi, [rel io_buf]               ; rsi = 64KB aligned I/O buffer
    mov edx, 65536                      ; rdx = 64KB chunk size
    syscall
    cmp rax, 0                          ; EOF (0) or error (<0)?
    jle .done_file

    ; Pad remainder of 512B block with zeros: rem = rax & 511
    mov rcx, rax
    and rcx, 511                        ; fast modulo 512 via bitmask
    jz .write_blk                       ; already 512B-aligned
    mov rdx, 512
    sub rdx, rcx                        ; rdx = zero padding bytes needed (1..511)
    lea rdi, [rel io_buf]
    add rdi, rax                        ; rdi = end of read data
    add rax, rdx                        ; rax = padded write length
.pz:
    mov byte [rdi], 0
    inc rdi
    dec rdx
    jnz .pz
.write_blk:
    mov rdx, rax                        ; rdx = 512B-aligned byte count
    mov eax, SYS_WRITE                  ; rax = 1 (__NR_write)
    mov edi, r15d                       ; rdi = archive fd
    lea rsi, [rel io_buf]
    syscall
    jmp .copy_data

.done_file:
    pop rdi                             ; pop in_fd from stack
    mov eax, SYS_CLOSE                  ; rax = 3 (__NR_close)
    syscall
.next_file:
    inc rbp                             ; next argv index
    jmp .file_loop

.write_eof:
    ; POSIX tar requires two 512-byte zero blocks (1024 bytes) at end of archive
    vpxor ymm0, ymm0, ymm0
    lea rdi, [rel io_buf]
    mov ecx, 32                         ; 1024 bytes = 32 x 32B
.zeof:
    vmovdqa [rdi], ymm0
    add rdi, 32
    dec ecx
    jnz .zeof
    vzeroupper
    WRITE_FD r15d, io_buf, 1024
    mov eax, SYS_CLOSE
    mov edi, r15d
    syscall
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0

.cmd_list:
    mov eax, SYS_OPEN
    mov rdi, r14
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov r15d, eax
.list_lp:
    mov eax, SYS_READ
    mov edi, r15d
    lea rsi, [rel hdr_blk]
    mov edx, 512
    syscall
    cmp rax, 512
    jl .done_close
    cmp byte [rel hdr_blk], 0
    je .done_close

    lea rsi, [rel hdr_blk]
    xor edx, edx
.nl_l:
    cmp byte [rsi + rdx], 0
    je .nl_p
    inc edx
    jmp .nl_l
.nl_p:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, nl, 1

    lea rsi, [rel hdr_blk + 124]
    mov ecx, 12
    call parse_octal
    add rax, 511
    and rax, ~511
    ; Skip payload blocks
.skip_lp:
    test rax, rax
    jz .list_lp
    mov rdx, 65536
    cmp rax, rdx
    cmovl rdx, rax
    push rax
    mov eax, SYS_READ
    mov edi, r15d
    lea rsi, [rel io_buf]
    syscall
    pop rax
    sub rax, rdx
    jmp .skip_lp

.cmd_extract:
    mov eax, SYS_OPEN
    mov rdi, r14
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .err
    mov r15d, eax
.ext_lp:
    mov eax, SYS_READ
    mov edi, r15d
    lea rsi, [rel hdr_blk]
    mov edx, 512
    syscall
    cmp rax, 512
    jl .done_close
    cmp byte [rel hdr_blk], 0
    je .done_close

    lea rsi, [rel hdr_blk + 124]
    mov ecx, 12
    call parse_octal
    mov rbx, rax                        ; file size

    mov eax, SYS_OPEN
    lea rdi, [rel hdr_blk]
    mov esi, O_CREAT_W
    mov edx, 0644o
    syscall
    test eax, eax
    js .done_close
    push rax                            ; out fd

    mov rbp, rbx
    add rbp, 511
    and rbp, ~511                       ; padded bytes to read
.ext_cp:
    test rbp, rbp
    jz .ext_done
    mov rdx, 65536
    cmp rbp, rdx
    cmovl rdx, rbp
    mov eax, SYS_READ
    mov edi, r15d
    lea rsi, [rel io_buf]
    syscall
    test rax, rax
    jle .ext_done
    sub rbp, rax

    mov rcx, rbx
    cmp rax, rcx
    cmovl rcx, rax
    test rcx, rcx
    jz .ext_cp
    sub rbx, rcx
    mov rdx, rcx
    mov eax, SYS_WRITE
    mov rdi, [rsp]
    lea rsi, [rel io_buf]
    syscall
    jmp .ext_cp

.ext_done:
    pop rdi
    mov eax, SYS_CLOSE
    syscall
    jmp .ext_lp

.done_close:
    mov eax, SYS_CLOSE
    mov edi, r15d
    syscall
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0

.err:
    EXIT_CODE 1

; --- Helpers (placed after _start local labels) ---
write_octal:
    lea rcx, [rsi - 1]
    mov byte [rdi + rcx], 0
.ol:
    test rcx, rcx
    jz .od
    dec rcx
    mov rdx, rax
    and edx, 7
    add dl, '0'
    mov [rdi + rcx], dl
    shr rax, 3
    jmp .ol
.od:
    ret

parse_octal:
    xor eax, eax
.pl:
    test rcx, rcx
    jz .pd
    movzx edx, byte [rsi]
    cmp dl, '0'
    jl .next_o
    cmp dl, '7'
    jg .next_o
    shl rax, 3
    sub dl, '0'
    add rax, rdx
.next_o:
    inc rsi
    dec rcx
    jmp .pl
.pd:
    ret

avx2_tar_checksum:
    ; Computes 512-byte unsigned byte sum of [rsi] using AVX2 vpsadbw
    vpxor ymm0, ymm0, ymm0              ; ymm0 = 0 (reference vector for SAD)
    vpxor ymm1, ymm1, ymm1              ; ymm1 = 4 x uint64 partial sum accumulators
    mov ecx, 16                         ; 16 iterations * 32 bytes = 512 bytes
.cs_lp:
    vmovdqa ymm2, [rsi]                 ; aligned 32-byte load from hdr_blk
    vpsadbw ymm2, ymm2, ymm0            ; sum absolute diffs |byte - 0| per 8-byte lane -> 4 x uint64
    vpaddq  ymm1, ymm1, ymm2            ; accumulate 4 x 64-bit sums into ymm1
    add rsi, 32                         ; advance 32 bytes
    dec ecx                             ; ecx-- (updates ZF)
    jnz .cs_lp
    ; Horizontal reduction of 4 x uint64 in ymm1 -> scalar rax
    vextracti128 xmm2, ymm1, 1          ; extract upper 128 bits (lanes 2,3) into xmm2
    vpaddq  xmm1, xmm1, xmm2            ; xmm1 = [lane0+lane2, lane1+lane3]
    pshufd  xmm2, xmm1, 0x4E            ; swap high/low 64-bit halves (0b01_00_11_10)
    vpaddq  xmm1, xmm1, xmm2            ; xmm1[63:0] = total 512-byte sum
    vmovq   rax, xmm1                   ; move 64-bit sum to rax
    vzeroupper                          ; clear upper YMM state
    ret
