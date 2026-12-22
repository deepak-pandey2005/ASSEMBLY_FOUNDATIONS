; ==============================================================================
; projects/07_mmap_key_value_store/mkvstore_opt.asm
; AVX2 32-Byte Key-Compare Memory-Mapped Key-Value Store (Zero-Libc)
; Binary-compatible with mkvstore_unopt.asm (data.mkv).
; ==============================================================================
; CPU EXECUTION VISUALIZATION (AVX2 32-Byte Parallel Key Compare & Dispatch)
; ==============================================================================
;
;  +-------------------------------------------------------------------------+
;  | 1. 4-Byte SWAR Command Dispatch (.dispatch):                            |
;  |    EAX = [argv[1]] & 0x00FFFFFF -> CMP "set" | "get" | [r13] == "dump"  |
;  | 2. Build 32-Byte Needle in YMM15 (.build_needle):                       |
;  |    VPXOR YMM0 -> zero key_needle[0..31], set [0]=1, copy argv[2]        |
;  |    VMOVDQA YMM15 = [ 0x01 | key[31] (NUL-padded) ]  (256-bit pattern!)  |
;  +-------------------------------------------------------------------------+
;                                      |
;                                      v
;  +==================== AVX2 32-BYTE SLOT SCAN (.set_scan / .get_scan) =====+
;  |  For each 64-byte slot at [RBX]:                                        |
;  |    VMOVDQU  YMM0, [RBX]           (load [status | key[31]] in 1 op)     |
;  |    VPCMPEQB YMM1, YMM0, YMM15     (compare all 32 bytes simultaneously) |
;  |    VPMOVMSKB EDX, YMM1            (extract 32-bit match mask)           |
;  |    CMP EDX, -1                    (all 32 bits 1 -> exact key match!)   |
;  |                                                                         |
;  |  On .set_write_slot:                                                    |
;  |    VMOVDQU [RBX], YMM15           (write status=1 + key[31] in 1 op!)   |
;  |    VPXOR YMM0 -> VMOVDQU [RBX+32], YMM0 (zero value[32] in 1 op!)       |
;  |    SYS_MSYNC(MS_SYNC) -> VZEROUPPER -> SYS_MUNMAP -> SYS_CLOSE -> EXIT  |
;  +=========================================================================+
;
; Byte-by-Byte data.mkv Binary Layout (4,112 bytes):
;   Header (16B): [0..3] "SMKV" (0x564B4D53) | [4..7] ver=1 | [8..15] max_slots=64
;   Slot i (64B): [0] status (0=free,1=used) | [1..31] key[31] | [32..63] value[32]
; ==============================================================================

%include "../../lib/io.inc"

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
    mov r12, [rsp]                      ; argc: load 64-bit arg count from top of stack into R12
    cmp r12, 2                          ; RFLAGS = argc - 2 (sets SF/ZF/CF for signed comparison)
    jl .usage                           ; Branch to .usage if SF != OF (argc < 2)
    mov r13, [rsp + 16]                 ; argv[1]: skip [rsp]=argc and [rsp+8]=argv[0], load ptr

    ; Open/create & ftruncate & mmap data.mkv
    mov eax, SYS_OPEN                   ; EAX = 2 (zero-extends RAX); syscall number for open()
    lea rdi, [rel db_filename]          ; RDI = RIP-relative address of "data.mkv" (arg1)
    mov esi, O_RDWR | O_CREAT           ; ESI = 0x42 (zero-extends RSI); read/write + create (arg2)
    mov edx, 0644o                      ; EDX = 0644 octal (zero-extends RDX); file mode (arg3)
    syscall                             ; Ring-3 -> Ring-0: RAX = fd_db or -errno; clobbers RCX/R11
    test eax, eax                       ; SF = sign bit of 32-bit fd, ZF = (fd == 0)
    js .fatal                           ; Branch if SF=1 (negative return = open failed)
    mov [rel fd_db], rax                ; Store 64-bit file descriptor in BSS [fd_db]

    mov eax, SYS_FTRUNCATE              ; EAX = 77 (zero-extends RAX); syscall ftruncate()
    mov rdi, [rel fd_db]                ; RDI = fd_db (arg1)
    mov esi, TOTAL_DB_SIZE              ; ESI = 4112 bytes (16B header + 64*64B slots, arg2)
    syscall                             ; Ring-3 -> Ring-0: ensure backing file is 4,112 bytes

    mov eax, SYS_MMAP                   ; EAX = 9 (zero-extends RAX); syscall mmap()
    xor edi, edi                        ; RDI = NULL (arg1: let kernel choose virtual address)
    mov esi, TOTAL_DB_SIZE              ; ESI = 4112 bytes mapped length (arg2)
    mov edx, PROT_READ | PROT_WRITE     ; EDX = 0x3 (PROT_READ|PROT_WRITE page flags, arg3)
    mov r10d, MAP_SHARED                ; R10D = 0x1 (MAP_SHARED: writes sync to file, arg4)
    mov r8, [rel fd_db]                 ; R8 = fd_db (arg5)
    xor r9d, r9d                        ; R9 = 0 byte file offset (arg6)
    syscall                             ; Ring-3 -> Ring-0: RAX = mapped VA or -4095..-1 error
    cmp rax, -4095                      ; Unsigned compare against 0xFFFFFFFFFFFFF001
    jae .fatal                          ; Branch if CF=0 (RAX in [-4095..-1], mmap error)
    mov [rel db_ptr], rax               ; Save base virtual address of mapped DB in BSS [db_ptr]

    ; Initialize header if magic != SMKV
    cmp dword [rax], DB_MAGIC           ; Compare first 4 bytes at [RAX] with "SMKV" (0x564B4D53)
    je .dispatch                        ; ZF=1 -> header already initialized, skip init
    mov dword [rax], DB_MAGIC           ; Write 32-bit magic "SMKV" to mapped page [db_ptr+0]
    mov dword [rax + 4], DB_VERSION     ; Write 32-bit version=1 to mapped page [db_ptr+4]
    mov qword [rax + 8], MAX_SLOTS      ; Write 64-bit max_slots=64 to mapped page [db_ptr+8]

.dispatch:
    ; Fast 4-byte command dispatch
    mov eax, [r13]                      ; Load first 4 bytes of argv[1] into EAX (zero-extends RAX)
    and eax, 0x00FFFFFF                 ; Mask off 4th byte (NUL or extra char) -> 3-byte ASCII
    cmp eax, 0x00746573                 ; "set" (little-endian: 's'=0x73, 'e'=0x65, 't'=0x74)
    je .cmd_set                         ; ZF=1 -> execute set subcommand
    cmp eax, 0x00746567                 ; "get" (little-endian: 'g'=0x67, 'e'=0x65, 't'=0x74)
    je .cmd_get                         ; ZF=1 -> execute get subcommand
    cmp dword [r13], 0x706D7564         ; "dump" (4-byte LE compare: 'd','u','m','p')
    je .cmd_dump                        ; ZF=1 -> execute dump subcommand
    jmp .usage                          ; Unrecognized command -> print usage and exit(1)

.build_needle:
    ; Zero-pad key_needle[0..31], set [0]=1, copy up to 30 chars of argv[2]
    vpxor ymm0, ymm0, ymm0              ; YMM0 = 256 bits of zero (AVX2 zeroing idiom)
    vmovdqa [rel key_needle], ymm0      ; Aligned 32-byte store: zero key_needle[0..31] in BSS
    mov byte [rel key_needle], 1        ; Set status byte [0] = 1 (active slot marker)
    mov rsi, [rsp + 24 + 8]             ; argv[2] (called via `call`, +8 for ret addr)
    lea rdi, [rel key_needle + 1]       ; RDI = destination &key_needle[1] (31-byte key field)
    xor ecx, ecx                        ; RCX = 0 (loop byte index, zero-extended)
.cp_k:
    cmp ecx, 30                         ; Max 30 key bytes (leaves byte 31 as NUL terminator)
    jge .cp_done                        ; Branch if ECX >= 30
    mov al, [rsi + rcx]                 ; Load argv[2][rcx] into AL
    test al, al                         ; ZF=1 if NUL terminator reached
    jz .cp_done                         ; Stop copying on NUL byte
    mov [rdi + rcx], al                 ; Store byte into key_needle[1 + rcx]
    inc ecx                             ; ECX++ (updates ZF/SF/OF, preserves CF)
    jmp .cp_k                           ; Loop to next character
.cp_done:
    vmovdqa ymm15, [rel key_needle]     ; ymm15 = 32-byte search pattern
    ret                                 ; Pop return address from [RSP] into RIP

.cmd_set:
    cmp r12, 4                          ; Need argc >= 4 ("set <key> <val>")
    jl .usage                           ; Branch if R12 < 4
    call .build_needle                  ; Build 32-byte search pattern in YMM15

    mov rbx, [rel db_ptr]               ; RBX = base pointer of mmap'd database
    add rbx, HEADER_SIZE                ; RBX += 16 -> point to Slot 0
    xor rcx, rcx                        ; RCX = 0 (slot index 0..63)
    mov r8, -1                          ; first free slot ptr

.set_scan:
    cmp rcx, MAX_SLOTS                  ; Checked all 64 slots?
    jge .set_insert                     ; Not found -> insert into first free slot R8
    vmovdqu ymm0, [rbx]                 ; Load slot[0..31] ([status | key[31]])
    vpcmpeqb ymm1, ymm0, ymm15          ; Parallel 32-byte equality mask (0xFF per match)
    vpmovmskb edx, ymm1                 ; Pack 32 byte MSBs into 32-bit EDX
    cmp edx, -1                         ; All 32 bits == 1 (0xFFFFFFFF)?
    je .set_write_slot                  ; exact 32-byte match!
    cmp byte [rbx], 0                   ; Is slot empty (status == 0)?
    jne .set_next
    cmp r8, -1                          ; Already recorded a free slot?
    jne .set_next
    mov r8, rbx                         ; Save first free slot pointer
.set_next:
    add rbx, SLOT_SIZE                  ; Advance to next 64-byte slot
    inc rcx
    jmp .set_scan

.set_insert:
    cmp r8, -1                          ; No free slots?
    je .cleanup_err
    mov rbx, r8                         ; Use first free slot

.set_write_slot:
    vmovdqu [rbx], ymm15                ; write status=1 + padded key[31] in 1 instruction!
    ; Zero value[32..63] and copy argv[3]
    vpxor ymm0, ymm0, ymm0              ; YMM0 = 32 zero bytes
    vmovdqu [rbx + 32], ymm0            ; Clear value[0..31] in 1 instruction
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
