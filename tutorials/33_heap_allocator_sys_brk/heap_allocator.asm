; ==============================================================================
; tutorials/33_heap_allocator_sys_brk/heap_allocator.asm
; Custom Dynamic Heap Allocator (malloc and free) in Pure x86-64 Assembly.
;
; Uses sys_brk (Syscall 12) to expand the program break and manages
; allocated/freed blocks using a metadata linked list header:
;
; Header Layout (24 bytes):
;   offset 0  : uint64_t size       ; Payload size (bytes)
;   offset 8  : uint64_t is_free    ; 1 = free, 0 = allocated
;   offset 16 : void* next          ; Pointer to next chunk header (or 0)

;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <unistd.h>
; #include <stdint.h>
;
; // 24-byte block metadata header prepended before each heap payload
; typedef struct block_header {
;     uint64_t size;             // Payload capacity in bytes (offset 0)
;     uint64_t is_free;          // 1 = available, 0 = allocated (offset 8)
;     struct block_header *next; // Pointer to next block header in list (offset 16)
; } block_header_t;
;
; static block_header_t *heap_head = NULL;
; static void *current_brk = NULL;
;
; void *asm_malloc(uint64_t size) {
;     // 1. Round requested size up to 8-byte boundary
;     size = (size + 7) & ~7ULL;
;
;     // 2. Search free-list for a reusable block
;     block_header_t *curr = heap_head;
;     block_header_t *prev = NULL;
;     while (curr) {
;         if (curr->is_free && curr->size >= size) {
;             curr->is_free = 0; // Mark allocated
;             return (void *)(curr + 1); // Return pointer to payload right after header
;         }
;         prev = curr;
;         curr = curr->next;
;     }
;
;     // 3. No suitable free block found: expand process heap via sys_brk
;     void *old_brk = current_brk;
;     void *new_brk = (char *)old_brk + sizeof(block_header_t) + size;
;     if (brk(new_brk) != 0) return NULL; // Allocation failed
;     current_brk = new_brk;
;
;     // Initialize new block metadata
;     block_header_t *new_block = (block_header_t *)old_brk;
;     new_block->size = size;
;     new_block->is_free = 0;
;     new_block->next = NULL;
;
;     if (prev) prev->next = new_block;
;     else heap_head = new_block;
;
;     return (void *)(new_block + 1);
; }
;
; void asm_free(void *payload_ptr) {
;     if (!payload_ptr) return;
;     // Header is located exactly sizeof(block_header_t) bytes before payload
;     block_header_t *header = (block_header_t *)payload_ptr - 1;
;     header->is_free = 1;
; }
; ==============================================================================
;
; CPU & VIRTUAL MEMORY HEAP EXECUTION VISUALIZATION (sys_brk + Free-List):
;
;   1. Query initial break: sys_brk(0) -> returns current_brk (end of .bss)
;   2. asm_malloc(64) & asm_malloc(128) expand heap via sys_brk(new_brk):
;
;   [initial_brk]                                                    [current_brk]
;   +------------------------+-------------+------------------------+-------------+
;   | Header 1 (24B)         | Payload 1   | Header 2 (24B)         | Payload 2   |
;   | size=64, free=0, next -+-> Header 2  | size=128, free=0, next=0             |
;   +------------------------+-------------+------------------------+-------------+
;                            ^ ptr1 (R12)                           ^ ptr2 (R13)
;
;   3. asm_free(ptr1): computes [RDI - 24] -> sets Header1.is_free = 1 (0 syscalls!)
;   4. asm_malloc(32): walks heap_head -> finds Header1 (is_free==1 && size>=32)
;      -> sets Header1.is_free = 0 -> returns ptr3 == ptr1 (NO sys_brk needed!)
; ==============================================================================

global _start

%define SYS_WRITE 1                     ; Linux x86-64 syscall #1
%define SYS_BRK   12                    ; Linux x86-64 syscall #12 (adjusts mm->brk)
%define SYS_EXIT  60                    ; Linux x86-64 syscall #60
%define STDOUT    1                     ; Standard output fd

; Size of our block header metadata (3 * 8 bytes = 24 bytes)
%define HEADER_SIZE 24

section .data
    title_msg       db "+================================================+", 10
                    db "|    CUSTOM HEAP MEMORY ALLOCATOR (sys_brk)      |", 10
                    db "+================================================+", 10
    len_title       equ $ - title_msg

    msg_init_brk    db "[+] Initial process program break address: 0x"
    len_init_brk    equ $ - msg_init_brk

    msg_alloc_1     db "[+] asm_malloc(64): Allocated 64 bytes at payload address: 0x"
    len_alloc_1     equ $ - msg_alloc_1

    msg_alloc_2     db "[+] asm_malloc(128): Allocated 128 bytes at payload address: 0x"
    len_alloc_2     equ $ - msg_alloc_2

    msg_free_1      db "[+] asm_free(ptr1): Marked block 1 as FREE in linked list metadata.", 10
    len_free_1      equ $ - msg_free_1

    msg_alloc_reuse db "[+] asm_malloc(32): Reused freed block 1 without expanding heap break!", 10
    len_alloc_reuse equ $ - msg_alloc_reuse

    msg_verify_ok   db "[+] Heap allocation, reuse, and write verification PASSED!", 10
    len_verify_ok   equ $ - msg_verify_ok

    newline         db 10

    ; Head of our linked list of heap chunks (8-byte aligned for atomic/fast QWORD access)
    align 8
    heap_head       dq 0                ; Pointer to first block_header_t (NULL initially)
    current_brk     dq 0                ; Cached kernel program break address

section .bss
    hex_buf         resb 16             ; Scratch buffer for 16-char hex address formatting

section .text

_start:
    ; Print Title Banner
    mov     rax, SYS_WRITE              ; Syscall #1: sys_write
    mov     rdi, STDOUT                 ; Arg0 (RDI): stdout
    lea     rsi, [rel title_msg]        ; Arg1 (RSI): banner string
    mov     rdx, len_title              ; Arg2 (RDX): length
    syscall

    ; 1. Query initial program break: sys_brk(0)
    ; Passing 0 (an invalid/lower address) causes kernel sys_brk() to return current mm->brk.
    mov     rax, SYS_BRK                ; Syscall #12: sys_brk
    xor     rdi, rdi                    ; Arg0 (RDI): 0 -> query current break address
    syscall                             ; RAX = current program break VA
    mov     [rel current_brk], rax      ; Cache initial break in .data

    ; Print initial break address
    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_init_brk]
    mov     rdx, len_init_brk
    syscall

    mov     rax, [rel current_brk]      ; Load initial break for hex formatting
    lea     rdi, [rel hex_buf]          ; Output buffer
    call    to_hex_str                  ; Format 64-bit pointer as 16 hex digits

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel hex_buf]
    mov     rdx, 16
    syscall

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel newline]
    mov     rdx, 1
    syscall

    ; --------------------------------------------------------------------------
    ; Test Case 1: Allocate first chunk of 64 bytes
    ; --------------------------------------------------------------------------
    mov     rdi, 64                     ; Arg0 (RDI): 64-byte payload request
    call    asm_malloc                  ; Returns payload pointer in RAX
    mov     r12, rax                    ; Save ptr1 in callee-saved R12

    ; Verify writing to allocated heap payload (proves kernel mapped RW page!)
    mov     dword [r12], 0x41424344     ; Write 4 bytes ("DCBA" in LE) to heap memory

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_alloc_1]
    mov     rdx, len_alloc_1
    syscall

    mov     rax, r12                    ; Format ptr1
    lea     rdi, [rel hex_buf]
    call    to_hex_str

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel hex_buf]
    mov     rdx, 16
    syscall

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel newline]
    mov     rdx, 1
    syscall

    ; --------------------------------------------------------------------------
    ; Test Case 2: Allocate second chunk of 128 bytes
    ; --------------------------------------------------------------------------
    mov     rdi, 128                    ; Arg0 (RDI): 128-byte payload request
    call    asm_malloc                  ; Expands break again
    mov     r13, rax                    ; Save ptr2 in callee-saved R13

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_alloc_2]
    mov     rdx, len_alloc_2
    syscall

    mov     rax, r13                    ; Format ptr2
    lea     rdi, [rel hex_buf]
    call    to_hex_str

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel hex_buf]
    mov     rdx, 16
    syscall

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel newline]
    mov     rdx, 1
    syscall

    ; --------------------------------------------------------------------------
    ; Test Case 3: Free first chunk (ptr1)
    ; --------------------------------------------------------------------------
    mov     rdi, r12                    ; Arg0 (RDI): ptr1
    call    asm_free                    ; Marks block 1 header as is_free = 1

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_free_1]
    mov     rdx, len_free_1
    syscall

    ; --------------------------------------------------------------------------
    ; Test Case 4: Allocate 32 bytes (should fit inside freed 64-byte block 1!)
    ; --------------------------------------------------------------------------
    mov     rdi, 32                     ; Arg0 (RDI): 32 bytes (<= 64 bytes of block 1)
    call    asm_malloc                  ; Walks free list, finds block 1, returns ptr1
    mov     r14, rax                    ; Save ptr3 in R14

    ; If allocator properly reused block 1, r14 must equal r12!
    cmp     r14, r12                    ; Verify ptr3 == ptr1
    jne     .error_reuse                ; Fail if allocator unnecessarily grew heap

    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_alloc_reuse]
    mov     rdx, len_alloc_reuse
    syscall

    ; Print success confirmation
    mov     rax, SYS_WRITE
    mov     rdi, STDOUT
    lea     rsi, [rel msg_verify_ok]
    mov     rdx, len_verify_ok
    syscall

    ; Exit cleanly
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit
    xor     rdi, rdi                    ; Arg0 (RDI): status = 0
    syscall

.error_reuse:
    mov     rax, SYS_EXIT               ; Syscall #60: sys_exit
    mov     rdi, 1                      ; Arg0 (RDI): status = 1 (error)
    syscall

; ==============================================================================
; asm_malloc(uint64_t size) -> void* payload_ptr
; Input:  RDI = size of requested payload in bytes
; Output: RAX = pointer to allocated memory payload (or 0 if failed)
; Preserves: RBX, R12, R13 (callee-saved per SysV AMD64 ABI)
; ==============================================================================
asm_malloc:
    push    rbx                         ; Save callee-saved registers
    push    r12
    push    r13

    ; Align requested size up to an 8-byte boundary: (size + 7) & ~7
    add     rdi, 7                      ; Add 7 to round up
    and     rdi, ~7                     ; Clear low 3 bits (mask = 0xFFFFFFFFFFFFFFF8)
    mov     r12, rdi                    ; r12 = 8-byte aligned requested size

    ; 1. Search free-list starting at heap_head (first-fit strategy)
    mov     rbx, [rel heap_head]        ; rbx = curr block header
    xor     r13, r13                    ; r13 = prev block header (for tail linking)

.search_loop:
    test    rbx, rbx                    ; Is curr == NULL? (macro-op fuses with jz)
    jz      .no_free_block_found        ; Reached end of list -> must call sys_brk

    ; Check if current block is free: curr->is_free == 1 (offset +8)
    cmp     qword [rbx + 8], 1
    jne     .next_block                 ; Block is in use -> advance

    ; Check if current block is large enough: curr->size >= r12 (offset +0)
    cmp     qword [rbx], r12
    jae     .reuse_found                ; Unsigned >= (Above or Equal) -> reuse!

.next_block:
    mov     r13, rbx                    ; prev = curr
    mov     rbx, [rbx + 16]             ; curr = curr->next (offset +16)
    jmp     .search_loop

.reuse_found:
    ; Mark block as in-use and return payload pointer (header + 24)
    mov     qword [rbx + 8], 0          ; curr->is_free = 0
    lea     rax, [rbx + HEADER_SIZE]    ; RAX = (void *)(curr + 1)
    jmp     .malloc_done

.no_free_block_found:
    ; We need to expand the heap via sys_brk!
    ; New program break = current_brk + HEADER_SIZE + requested_size
    mov     rax, [rel current_brk]      ; Load current break
    mov     rbx, rax                    ; rbx = old break (start of new block header)

    lea     rdi, [rax + HEADER_SIZE + r12] ; Arg0 (RDI): desired new program break
    mov     rax, SYS_BRK                ; Syscall #12: sys_brk(new_brk)
    syscall                             ; Kernel updates mm->brk & maps new zeroed pages

    ; Check if sys_brk succeeded (kernel returns new break on success, old break on OOM)
    cmp     rax, rdi
    jne     .malloc_failed

    ; Update current_brk record
    mov     [rel current_brk], rax

    ; Initialize new 24-byte block header at rbx:
    mov     [rbx + 0], r12              ; +0:  size = aligned size
    mov     qword [rbx + 8], 0          ; +8:  is_free = 0 (allocated)
    mov     qword [rbx + 16], 0         ; +16: next = NULL

    ; Link new block into the singly-linked list
    test    r13, r13                    ; Was there a previous tail block?
    jz      .set_head                   ; No -> list was empty, set heap_head
    mov     [r13 + 16], rbx             ; Yes -> tail->next = new_block
    jmp     .return_new_payload

.set_head:
    mov     [rel heap_head], rbx        ; heap_head = new_block

.return_new_payload:
    lea     rax, [rbx + HEADER_SIZE]    ; Return payload pointer right after 24B header
    jmp     .malloc_done

.malloc_failed:
    xor     rax, rax                    ; Return NULL (0) on allocation failure

.malloc_done:
    pop     r13                         ; Restore callee-saved registers in reverse order
    pop     r12
    pop     rbx
    ret

; ==============================================================================
; asm_free(void* payload_ptr)
; Input: RDI = pointer to memory returned by asm_malloc
; ==============================================================================
asm_free:
    test    rdi, rdi                    ; Guard against free(NULL)
    jz      .free_done

    ; Locate header: payload_ptr - HEADER_SIZE (24 bytes before payload)
    lea     rax, [rdi - HEADER_SIZE]    ; RAX = block_header_t *header
    mov     qword [rax + 8], 1          ; header->is_free = 1 (available for reuse)

.free_done:
    ret

; ==============================================================================
; Helper: Convert 64-bit value in RAX to 16 hex characters in buffer RDI
; ==============================================================================
to_hex_str:
    mov     rcx, 16                     ; 16 nibbles in a 64-bit integer
.hex_loop:
    rol     rax, 4                      ; Rotate top 4 bits into bits [3:0]
    mov     dl, al                      ; Extract low byte
    and     dl, 0x0F                    ; Mask to 4-bit nibble (0..15)
    cmp     dl, 10                      ; Decimal (0..9) or Hex (10..15)?
    jl      .is_digit
    add     dl, 'A' - 10                ; Convert 10..15 -> 'A'..'F'
    jmp     .store_char
.is_digit:
    add     dl, '0'                     ; Convert 0..9 -> '0'..'9'
.store_char:
    mov     [rdi], dl                   ; Store ASCII char
    inc     rdi                         ; Advance destination pointer
    dec     rcx                         ; Decrement nibble count
    jnz     .hex_loop                   ; Loop until all 16 digits written
    ret
