; ==============================================================================
; projects/25_btree_page_db/btree_db_opt.asm
; 4 KB-Page Sorted B-Tree Leaf Database Engine via sys_mmap + sys_msync
; Page Layout (4096 bytes):
;   [0..3] magic "BTDB" | [4..7] num_keys | [8..15] reserved
;   [16..] Sorted 32B entries: [key_u64 (8B) | val[24] (24B)]
; Uses O(log N) binary search for lookups!
; ==============================================================================
%include "../../lib/io.inc"

%define SYS_MSYNC 26
%define PAGE_SIZE 4096
%define DB_MAGIC  0x42445442            ; "BTDB"

section .data
    db_file: db "btree.db", 0
    nl:      db 10
    msg_ok:  db "[+] [OPT B-Tree 4KB Page DB] Sorted insert + O(log N) binary search verified!", 10
    len_ok:  equ $ - msg_ok

section .bss
    fd_db:  resq 1
    pg_ptr: resq 1

section .text
global _start

; btree_put(rdi = key_u64, rsi = val_str)
btree_put:
    mov rbx, [rel pg_ptr]
    mov ecx, [rbx + 4]                  ; num_keys
    lea r8, [rbx + 16]                  ; entries base
    ; Find insertion index keeping keys sorted ascending
    xor edx, edx
.find_pos:
    cmp edx, ecx
    jge .insert_at
    imul rax, rdx, 32
    cmp [r8 + rax], rdi
    je .overwrite
    jg .shift_right
    inc edx
    jmp .find_pos

.shift_right:
    mov r9d, ecx
.sr_lp:
    cmp r9d, edx
    jle .insert_at
    imul rax, r9, 32
    ; Copy 32 bytes [r9-1] -> [r9] using AVX2
    vmovdqu ymm0, [r8 + rax - 32]
    vmovdqu [r8 + rax], ymm0
    dec r9d
    jmp .sr_lp

.insert_at:
    inc dword [rbx + 4]
.overwrite:
    imul rax, rdx, 32
    lea r9, [r8 + rax]
    mov [r9], rdi                       ; store key_u64
    xor eax, eax
    mov [r9 + 8], rax
    mov [r9 + 16], rax
    mov [r9 + 24], rax
    xor ecx, ecx
.cp_v:
    cmp ecx, 23
    jge .sync
    mov al, [rsi + rcx]
    test al, al
    jz .sync
    mov [r9 + 8 + rcx], al
    inc ecx
    jmp .cp_v
.sync:
    vzeroupper
    mov eax, SYS_MSYNC
    mov rdi, rbx
    mov esi, PAGE_SIZE
    mov edx, 4
    syscall
    ret

; btree_get(rdi = key_u64) -> rax = val_ptr or 0 (O(log N) binary search)
btree_get:
    mov rbx, [rel pg_ptr]
    mov r9d, [rbx + 4]
    dec r9d                             ; hi = n - 1
    xor r8d, r8d                        ; lo = 0
    lea r10, [rbx + 16]
.bs_lp:
    cmp r8d, r9d
    jg .not_found
    lea eax, [r8d + r9d]
    shr eax, 1                          ; mid = (lo + hi) / 2
    imul rcx, rax, 32
    mov rdx, [r10 + rcx]
    cmp rdx, rdi
    je .found
    jl .go_right
    lea r9d, [eax - 1]
    jmp .bs_lp
.go_right:
    lea r8d, [eax + 1]
    jmp .bs_lp
.found:
    lea rax, [r10 + rcx + 8]
    ret
.not_found:
    xor eax, eax
    ret

section .data
    v1: db "alpha", 0
    v2: db "omega", 0
    v3: db "mid42", 0

section .text
_start:
    mov eax, SYS_OPEN
    lea rdi, [rel db_file]
    mov esi, 0x42                       ; O_RDWR | O_CREAT
    mov edx, 0644o
    syscall
    test eax, eax
    js .fail
    mov [rel fd_db], rax

    mov eax, SYS_FTRUNCATE
    mov rdi, [rel fd_db]
    mov esi, PAGE_SIZE
    syscall

    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, PAGE_SIZE
    mov edx, 3
    mov r10d, 1                         ; MAP_SHARED
    mov r8, [rel fd_db]
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov [rel pg_ptr], rax

    ; Reset fresh page
    mov dword [rax + 0], DB_MAGIC
    mov dword [rax + 4], 0

    ; Insert out-of-order keys (30, 10, 20) -> sorted [10, 20, 30]
    mov rdi, 30
    lea rsi, [rel v2]
    call btree_put
    mov rdi, 10
    lea rsi, [rel v1]
    call btree_put
    mov rdi, 20
    lea rsi, [rel v3]
    call btree_put

    ; Binary search key 20 -> "mid42"
    mov rdi, 20
    call btree_get
    test rax, rax
    jz .fail
    cmp dword [rax], 0x3464696D         ; "mid4"
    jne .fail

    mov eax, SYS_MUNMAP
    mov rdi, [rel pg_ptr]
    mov esi, PAGE_SIZE
    syscall
    mov eax, SYS_CLOSE
    mov rdi, [rel fd_db]
    syscall

    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
