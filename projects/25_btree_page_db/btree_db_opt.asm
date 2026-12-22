; ==============================================================================
; projects/25_btree_page_db/btree_db_opt.asm
; 4 KB-Page Sorted B-Tree Leaf Database Engine via sys_mmap + sys_msync
; Page Layout (4096 bytes):
;   [0..3] magic "BTDB" | [4..7] num_keys | [8..15] reserved
;   [16..] Sorted 32B entries: [key_u64 (8B) | val[24] (24B)]
; Uses O(log N) binary search for lookups!
;
; CPU Execution & Memory-Mapped 4 KiB Page Dataflow:
;   +-----------------------------------------------------------------------+
;   | 1. Ring-3 -> Ring-0 File-Backed Page Setup:                           |
;   |    SYS_OPEN("btree.db") -> SYS_FTRUNCATE(4096)                        |
;   |    SYS_MMAP(PROT_RW=3, MAP_SHARED=1, fd) -> [pg_ptr] (direct page I/O)|
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 2. btree_put(RDI=key, RSI=&val) - Sorted Insert + AVX2 Shift + msync: |
;   |    Linear scan [pg+16 ..] for key_u64 -> if greater, shift right:     |
;   |      vmovdqu ymm0, [r8+rax-32] -> vmovdqu [r8+rax], ymm0 (32B move!)  |
;   |    Write 8B key + 24B zeroed/copied value -> SYS_MSYNC(MS_SYNC=4)     |
;   +-----------------------------------------------------------------------+
;                                  |
;                                  v
;   +-----------------------------------------------------------------------+
;   | 3. btree_get(RDI=key) - O(log N) Binary Search:                       |
;   |    lo (R8D)=0, hi (R9D)=num_keys-1 -> mid = (lo + hi) >> 1            |
;   |    Compare [pg+16 + mid*32] vs RDI -> return &val[0] in RAX           |
;   |    Verify key(20) == "mid4" (0x3464696D) -> SYS_MUNMAP + SYS_CLOSE    |
;   +-----------------------------------------------------------------------+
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
    fd_db:  resq 1                      ; File descriptor of btree.db
    pg_ptr: resq 1                      ; Virtual address of MAP_SHARED 4 KiB page

section .text
global _start

; btree_put(rdi = key_u64, rsi = val_str)
btree_put:
    mov rbx, [rel pg_ptr]               ; RBX = base pointer to 4096-byte mapped page
    mov ecx, [rbx + 4]                  ; num_keys (32-bit load, zero-extends RCX)
    lea r8, [rbx + 16]                  ; entries base (skips 16-byte page header)
    ; Find insertion index keeping keys sorted ascending
    xor edx, edx                        ; EDX = insertion index i = 0
.find_pos:
    cmp edx, ecx                        ; Reached end of sorted entries?
    jge .insert_at
    imul rax, rdx, 32                   ; RAX = i * 32 (each B-Tree leaf entry is 32 bytes)
    cmp [r8 + rax], rdi                 ; Compare existing key_u64 vs new key in RDI
    je .overwrite                       ; Exact match -> overwrite value in place
    jg .shift_right                     ; Existing key > new key -> shift tail right to make room
    inc edx                             ; i++
    jmp .find_pos

.shift_right:
    mov r9d, ecx                        ; R9D = num_keys (shift from tail down to i)
.sr_lp:
    cmp r9d, edx                        ; Shifted all entries >= i?
    jle .insert_at
    imul rax, r9, 32                    ; RAX = dest byte offset (j * 32)
    ; Copy 32 bytes [r9-1] -> [r9] using AVX2
    vmovdqu ymm0, [r8 + rax - 32]       ; Unaligned 256-bit load of entire 32B entry[j-1]
    vmovdqu [r8 + rax], ymm0            ; Store entire 32B entry into entry[j] in 1 instruction
    dec r9d                             ; j--
    jmp .sr_lp

.insert_at:
    inc dword [rbx + 4]                 ; Increment num_keys in mapped page header
.overwrite:
    imul rax, rdx, 32                   ; RAX = target entry byte offset
    lea r9, [r8 + rax]                  ; R9 = &entries[i]
    mov [r9], rdi                       ; store key_u64 (bytes 0..7)
    xor eax, eax                        ; RAX = 0
    mov [r9 + 8], rax                   ; Zero-initialize 24-byte value field (bytes 8..31)
    mov [r9 + 16], rax
    mov [r9 + 24], rax
    xor ecx, ecx                        ; ECX = string copy index = 0
.cp_v:
    cmp ecx, 23                         ; Max 23 chars + NUL terminator in 24B slot
    jge .sync
    mov al, [rsi + rcx]                 ; Load byte from val_str
    test al, al                         ; NUL terminator?
    jz .sync
    mov [r9 + 8 + rcx], al              ; Store byte into value slot
    inc ecx
    jmp .cp_v
.sync:
    vzeroupper                          ; Clear upper 128 bits of YMM0 before syscall/return
    mov eax, SYS_MSYNC                  ; RAX = 26 (sys_msync)
    mov rdi, rbx                        ; RDI = page address
    mov esi, PAGE_SIZE                  ; RSI = 4096 bytes
    mov edx, 4                          ; RDX = MS_SYNC (synchronous flush to disk)
    syscall                             ; Ring-3 -> Ring-0 page cache flush
    ret

; btree_get(rdi = key_u64) -> rax = val_ptr or 0 (O(log N) binary search)
btree_get:
    mov rbx, [rel pg_ptr]               ; RBX = mapped page base
    mov r9d, [rbx + 4]                  ; R9D = num_keys
    dec r9d                             ; hi = n - 1
    xor r8d, r8d                        ; lo = 0
    lea r10, [rbx + 16]                 ; R10 = &entries[0]
.bs_lp:
    cmp r8d, r9d                        ; lo > hi -> key not present
    jg .not_found
    lea eax, [r8d + r9d]                ; EAX = lo + hi via AGU (no RFLAGS change)
    shr eax, 1                          ; mid = (lo + hi) / 2
    imul rcx, rax, 32                   ; RCX = mid * 32 (byte offset of entry[mid])
    mov rdx, [r10 + rcx]                ; RDX = entry[mid].key_u64
    cmp rdx, rdi                        ; Compare entry[mid].key vs target key in RDI
    je .found
    jl .go_right                        ; entry[mid].key < target -> search [mid+1 .. hi]
    lea r9d, [eax - 1]                  ; hi = mid - 1
    jmp .bs_lp
.go_right:
    lea r8d, [eax + 1]                  ; lo = mid + 1
    jmp .bs_lp
.found:
    lea rax, [r10 + rcx + 8]            ; Return pointer to 24-byte value string (+8)
    ret
.not_found:
    xor eax, eax                        ; Return NULL (0)
    ret

section .data
    v1: db "alpha", 0
    v2: db "omega", 0
    v3: db "mid42", 0

section .text
_start:
    mov eax, SYS_OPEN                   ; RAX = 2 (sys_open)
    lea rdi, [rel db_file]              ; RDI = &"btree.db"
    mov esi, 0x42                       ; O_RDWR | O_CREAT
    mov edx, 0644o                      ; Mode rw-r--r--
    syscall                             ; Ring-3 -> Ring-0; RAX = fd
    test eax, eax
    js .fail
    mov [rel fd_db], rax                ; Persist fd in .bss

    mov eax, SYS_FTRUNCATE              ; RAX = 77 (sys_ftruncate)
    mov rdi, [rel fd_db]                ; RDI = fd
    mov esi, PAGE_SIZE                  ; Ensure file is 4096 bytes for mmap
    syscall

    mov eax, SYS_MMAP                   ; RAX = 9 (sys_mmap)
    xor edi, edi                        ; RDI = NULL
    mov esi, PAGE_SIZE                  ; RSI = 4096
    mov edx, 3                          ; PROT_READ | PROT_WRITE
    mov r10d, 1                         ; MAP_SHARED (writes reflect directly to page cache/file)
    mov r8, [rel fd_db]                 ; R8 = fd
    xor r9d, r9d                        ; R9 = 0 (offset)
    syscall
    cmp rax, -4095                      ; Check [-4095, -1] kernel error range
    jae .fail
    mov [rel pg_ptr], rax               ; Save mapped page base pointer

    ; Reset fresh page
    mov dword [rax + 0], DB_MAGIC       ; Write "BTDB" magic at offset 0
    mov dword [rax + 4], 0              ; Initialize num_keys = 0 at offset 4

    ; Insert out-of-order keys (30, 10, 20) -> sorted [10, 20, 30]
    mov rdi, 30
    lea rsi, [rel v2]
    call btree_put                      ; Insert (30, "omega") -> [30]
    mov rdi, 10
    lea rsi, [rel v1]
    call btree_put                      ; Insert (10, "alpha") -> AVX2 shifts 30 right -> [10, 30]
    mov rdi, 20
    lea rsi, [rel v3]
    call btree_put                      ; Insert (20, "mid42") -> AVX2 shifts 30 right -> [10, 20, 30]

    ; Binary search key 20 -> "mid42"
    mov rdi, 20                         ; Target key = 20
    call btree_get                      ; O(log N) lookup -> RAX = &"mid42"
    test rax, rax                       ; NULL check
    jz .fail
    cmp dword [rax], 0x3464696D         ; "mid4" (little-endian 'm','i','d','4')
    jne .fail

    mov eax, SYS_MUNMAP                 ; Unmap 4 KiB page
    mov rdi, [rel pg_ptr]
    mov esi, PAGE_SIZE
    syscall
    mov eax, SYS_CLOSE                  ; Close btree.db fd
    mov rdi, [rel fd_db]
    syscall

    WRITE_FD STDOUT, msg_ok, len_ok     ; sys_write(1, msg_ok, len_ok)
    EXIT_CODE 0                         ; sys_exit(0)
.fail:
    EXIT_CODE 1                         ; sys_exit(1)
