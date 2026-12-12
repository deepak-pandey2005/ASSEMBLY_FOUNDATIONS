; ==============================================================================
; projects/07_mmap_key_value_store/mkvstore_opt.asm
; AVX2 32-Byte Key-Compare Memory-Mapped Key-Value Store (Zero-Libc)
; Binary-compatible with mkvstore_unopt.asm (data.mkv).
; ==============================================================================
; Byte-by-Byte data.mkv Binary Layout (4,112 bytes):
;   Header (16B): [0..3] "SMKV" (0x564B4D53) | [4..7] ver=1 | [8..15] max_slots=64
;   Slot i (64B): [0] status (0=free,1=used) | [1..31] key[31] | [32..63] value[32]
; ==============================================================================

%include "../common/io_helpers.inc"

global _start

%define SYS_MSYNC     26
%define SYS_FTRUNCATE 77
%define O_RDWR        0x0002
%define O_CREAT       0x0040
%define PROT_READ     0x1
%define PROT_WRITE    0x2
%define MAP_SHARED    0x01
%define MS_SYNC       0x04

%define DB_MAGIC      0x564B4D53
%define DB_VERSION    1
%define MAX_SLOTS     64
%define HEADER_SIZE   16
%define SLOT_SIZE     64
%define TOTAL_DB_SIZE (HEADER_SIZE + (MAX_SLOTS * SLOT_SIZE))

section .data
    db_filename     db "data.mkv", 0
    msg_usage       db "Usage: ./mkvstore_opt <set <key> <val> | get <key> | dump>", 10
    len_usage       equ $ - msg_usage
    msg_set_ok      db "[+] Key stored successfully.", 10
    len_set_ok      equ $ - msg_set_ok
    msg_not_found   db "[-] Key not found.", 10
    len_not_found   equ $ - msg_not_found
    msg_key_prefix  db "  [Key]: '", 0
    len_key_prefix  equ $ - msg_key_prefix - 1
    msg_val_mid     db "' => '", 0
    len_val_mid     equ $ - msg_val_mid - 1
    msg_val_end     db "'", 10
    newline         db 10

section .bss
    alignb 32
    key_needle:     resb 32             ; [0]=1 (active), [1..31]=padded key
    fd_db:          resq 1
    db_ptr:         resq 1

section .text

_start:
    mov r12, [rsp]                      ; argc
    cmp r12, 2
    jl .usage
    mov r13, [rsp + 16]                 ; argv[1]

    ; Open/create & ftruncate & mmap data.mkv
    mov eax, SYS_OPEN
    lea rdi, [rel db_filename]
    mov esi, O_RDWR | O_CREAT
    mov edx, 0644o
    syscall
    test eax, eax
    js .fatal
    mov [rel fd_db], rax

    mov eax, SYS_FTRUNCATE
    mov rdi, [rel fd_db]
    mov esi, TOTAL_DB_SIZE
    syscall

    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, TOTAL_DB_SIZE
    mov edx, PROT_READ | PROT_WRITE
    mov r10d, MAP_SHARED
    mov r8, [rel fd_db]
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fatal
    mov [rel db_ptr], rax

    ; Initialize header if magic != SMKV
    cmp dword [rax], DB_MAGIC
    je .dispatch
    mov dword [rax], DB_MAGIC
    mov dword [rax + 4], DB_VERSION
    mov qword [rax + 8], MAX_SLOTS

.dispatch:
    ; Fast 4-byte command dispatch
    mov eax, [r13]
    and eax, 0x00FFFFFF
    cmp eax, 0x00746573                 ; "set"
    je .cmd_set
    cmp eax, 0x00746567                 ; "get"
    je .cmd_get
    cmp dword [r13], 0x706D7564         ; "dump"
    je .cmd_dump
    jmp .usage

.build_needle:
    ; Zero-pad key_needle[0..31], set [0]=1, copy up to 30 chars of argv[2]
    vpxor ymm0, ymm0, ymm0
    vmovdqa [rel key_needle], ymm0
    mov byte [rel key_needle], 1
    mov rsi, [rsp + 24 + 8]             ; argv[2] (called via `call`, +8 for ret addr)
    lea rdi, [rel key_needle + 1]
    xor ecx, ecx
.cp_k:
    cmp ecx, 30
    jge .cp_done
    mov al, [rsi + rcx]
    test al, al
    jz .cp_done
    mov [rdi + rcx], al
    inc ecx
    jmp .cp_k
.cp_done:
    vmovdqa ymm15, [rel key_needle]     ; ymm15 = 32-byte search pattern
    ret

.cmd_set:
    cmp r12, 4
    jl .usage
    call .build_needle

    mov rbx, [rel db_ptr]
    add rbx, HEADER_SIZE
    xor rcx, rcx
    mov r8, -1                          ; first free slot ptr

.set_scan:
    cmp rcx, MAX_SLOTS
    jge .set_insert
    vmovdqu ymm0, [rbx]
    vpcmpeqb ymm1, ymm0, ymm15
    vpmovmskb edx, ymm1
    cmp edx, -1
    je .set_write_slot                  ; exact 32-byte match!
    cmp byte [rbx], 0
    jne .set_next
    cmp r8, -1
    jne .set_next
    mov r8, rbx
.set_next:
    add rbx, SLOT_SIZE
    inc rcx
    jmp .set_scan

.set_insert:
    cmp r8, -1
    je .cleanup_err
    mov rbx, r8

.set_write_slot:
    vmovdqu [rbx], ymm15                ; write status=1 + padded key[31] in 1 instruction!
    ; Zero value[32..63] and copy argv[3]
    vpxor ymm0, ymm0, ymm0
    vmovdqu [rbx + 32], ymm0
    mov rsi, [rsp + 32]                 ; argv[3]
    lea rdi, [rbx + 32]
    xor ecx, ecx
.cp_v:
    cmp ecx, 31
    jge .msync
    mov al, [rsi + rcx]
    test al, al
    jz .msync
    mov [rdi + rcx], al
    inc ecx
    jmp .cp_v

.msync:
    mov eax, SYS_MSYNC
    mov rdi, [rel db_ptr]
    mov esi, TOTAL_DB_SIZE
    mov edx, MS_SYNC
    syscall
    WRITE_FD STDOUT, msg_set_ok, len_set_ok
    jmp .cleanup_ok

.cmd_get:
    cmp r12, 3
    jl .usage
    call .build_needle
    mov rbx, [rel db_ptr]
    add rbx, HEADER_SIZE
    xor rcx, rcx
.get_scan:
    cmp rcx, MAX_SLOTS
    jge .not_found
    vmovdqu ymm0, [rbx]
    vpcmpeqb ymm1, ymm0, ymm15
    vpmovmskb edx, ymm1
    cmp edx, -1
    je .found_val
    add rbx, SLOT_SIZE
    inc rcx
    jmp .get_scan

.found_val:
    lea rsi, [rbx + 32]
    xor edx, edx
.vlen:
    cmp edx, 32
    jge .vp
    cmp byte [rsi + rdx], 0
    je .vp
    inc edx
    jmp .vlen
.vp:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, newline, 1
    jmp .cleanup_ok

.not_found:
    WRITE_FD STDOUT, msg_not_found, len_not_found
    jmp .cleanup_err

.cmd_dump:
    mov rbx, [rel db_ptr]
    add rbx, HEADER_SIZE
    xor r14d, r14d
.dump_loop:
    cmp r14d, MAX_SLOTS
    jge .cleanup_ok
    cmp byte [rbx], 1
    jne .dump_next
    WRITE_FD STDOUT, msg_key_prefix, len_key_prefix
    lea rsi, [rbx + 1]
    xor edx, edx
.kl:
    cmp byte [rsi + rdx], 0
    je .kp
    inc edx
    jmp .kl
.kp:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, msg_val_mid, len_val_mid
    lea rsi, [rbx + 32]
    xor edx, edx
.vl:
    cmp byte [rsi + rdx], 0
    je .vp2
    inc edx
    jmp .vl
.vp2:
    mov eax, SYS_WRITE
    mov edi, STDOUT
    syscall
    WRITE_FD STDOUT, msg_val_end, 2
.dump_next:
    add rbx, SLOT_SIZE
    inc r14d
    jmp .dump_loop

.cleanup_ok:
    vzeroupper
    mov eax, SYS_MUNMAP
    mov rdi, [rel db_ptr]
    mov esi, TOTAL_DB_SIZE
    syscall
    mov eax, SYS_CLOSE
    mov rdi, [rel fd_db]
    syscall
    EXIT_CODE 0

.cleanup_err:
    vzeroupper
    mov eax, SYS_MUNMAP
    mov rdi, [rel db_ptr]
    mov esi, TOTAL_DB_SIZE
    syscall
    mov eax, SYS_CLOSE
    mov rdi, [rel fd_db]
    syscall
.fatal:
    EXIT_CODE 1

.usage:
    WRITE_FD STDERR, msg_usage, len_usage
    EXIT_CODE 1
