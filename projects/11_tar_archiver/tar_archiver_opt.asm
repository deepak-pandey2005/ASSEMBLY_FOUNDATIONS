; ==============================================================================
; projects/11_tar_archiver/tar_archiver_opt.asm
; Optimized POSIX ustar tar Archiver & Extractor:
;   - AVX2 vpsadbw (16x32B sum-of-bytes) for 512B header checksum
;   - 64 KB block-aligned I/O buffer (128x fewer read/write syscalls)
;   - Full GNU tar interop: create / list / extract
; ==============================================================================
%include "../common/io_helpers.inc"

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
    mov r12, [rsp]                      ; argc
    cmp r12, 3
    jl .err
    mov r13, [rsp + 16]                 ; argv[1]
    mov r14, [rsp + 24]                 ; argv[2] = archive.tar

    mov eax, [r13]
    cmp eax, 0x61657263                 ; "crea" -> create
    je .cmd_create
    cmp eax, 0x7473696C                 ; "list"
    je .cmd_list
    cmp eax, 0x72747865                 ; "extr" -> extract
    je .cmd_extract
    jmp .err

.cmd_create:
    cmp r12, 4
    jl .err
    mov eax, SYS_OPEN
    mov rdi, r14
    mov esi, O_CREAT_W
    mov edx, 0644o
    syscall
    test eax, eax
    js .err
    mov r15d, eax                       ; archive fd

    mov rbp, 3                          ; argv index
.file_loop:
    cmp rbp, r12
    jge .write_eof

    mov rbx, [rsp + rbp*8 + 8]          ; filename
    mov eax, SYS_OPEN
    mov rdi, rbx
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .next_file
    push rax                            ; [rsp] = in_fd

    mov eax, SYS_FSTAT
    mov rdi, [rsp]
    lea rsi, [rel stat_buf]
    syscall

    ; Zero 512-byte header with AVX2
    vpxor ymm0, ymm0, ymm0
    lea rdi, [rel hdr_blk]
    mov ecx, 16
.zh:
    vmovdqa [rdi], ymm0
    add rdi, 32
    dec ecx
    jnz .zh
    vzeroupper

    ; Copy filename (up to 99B)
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
    lea rdi, [rel hdr_blk + 100]
    mov esi, 8
    mov eax, 0644o
    call write_octal

    lea rdi, [rel hdr_blk + 108]
    mov esi, 8
    xor eax, eax
    call write_octal

    lea rdi, [rel hdr_blk + 116]
    mov esi, 8
    xor eax, eax
    call write_octal

    lea rdi, [rel hdr_blk + 124]
    mov esi, 12
    mov rax, [rel stat_buf + STAT_SIZE_OFF]
    call write_octal

    lea rdi, [rel hdr_blk + 136]
    mov esi, 12
    mov rax, [rel stat_buf + STAT_MTIME_OFF]
    call write_octal

    ; Fill chksum[148..155] with spaces, set typeflag='0', "ustar\0"+"00"
    mov rax, 0x2020202020202020
    mov [rel hdr_blk + 148], rax
    mov byte [rel hdr_blk + 156], '0'
    mov rax, [rel magic_ustar]
    mov [rel hdr_blk + 257], rax

    ; Compute checksum using AVX2 vpsadbw
    lea rsi, [rel hdr_blk]
    call avx2_tar_checksum
    lea rdi, [rel hdr_blk + 148]
    mov esi, 7
    call write_octal
    mov byte [rel hdr_blk + 155], ' '

    WRITE_FD r15d, hdr_blk, 512

    ; Stream file in 64 KB chunks, padding final chunk to 512-byte boundary
.copy_data:
    mov eax, SYS_READ
    mov rdi, [rsp]
    lea rsi, [rel io_buf]
    mov edx, 65536
    syscall
    cmp rax, 0
    jle .done_file

    ; Pad remainder of 512B block with zeros
    mov rcx, rax
    and rcx, 511
    jz .write_blk
    mov rdx, 512
    sub rdx, rcx
    lea rdi, [rel io_buf]
    add rdi, rax
    add rax, rdx
.pz:
    mov byte [rdi], 0
    inc rdi
    dec rdx
    jnz .pz
.write_blk:
    mov rdx, rax
    mov eax, SYS_WRITE
    mov edi, r15d
    lea rsi, [rel io_buf]
    syscall
    jmp .copy_data

.done_file:
    pop rdi
    mov eax, SYS_CLOSE
    syscall
.next_file:
    inc rbp
    jmp .file_loop

.write_eof:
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
    vpxor ymm0, ymm0, ymm0
    vpxor ymm1, ymm1, ymm1
    mov ecx, 16
.cs_lp:
    vmovdqa ymm2, [rsi]
    vpsadbw ymm2, ymm2, ymm0
    vpaddq  ymm1, ymm1, ymm2
    add rsi, 32
    dec ecx
    jnz .cs_lp
    vextracti128 xmm2, ymm1, 1
    vpaddq  xmm1, xmm1, xmm2
    pshufd  xmm2, xmm1, 0x4E
    vpaddq  xmm1, xmm1, xmm2
    vmovq   rax, xmm1
    vzeroupper
    ret
