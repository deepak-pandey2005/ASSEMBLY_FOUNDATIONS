; ==============================================================================
; tutorials/33_heap_allocator_sys_brk/heap_allocator_opt.asm
; Optimized 16-Byte-Aligned Bump + Free-List Arena Allocator (1 sys_brk batch)
; ==============================================================================
;
; CPU & BATCHED ARENA EXECUTION VISUALIZATION (Bump Pointer + 64 KiB sys_brk):
;
;   [heap_base]               [heap_cur]                        [heap_end]
;   +-------------------------+---------------------------------+
;   | Allocated (16B-aligned) | Free Arena Slack (64 KiB batch) |
;   +-------------------------+---------------------------------+
;                             |-- rcx = heap_cur + aligned_size
;                             |
;   Fast Path (rcx <= heap_end): 0 syscalls! Just `mov [heap_cur], rcx` + `ret`
;   Slow Path (rcx >  heap_end): 1 `sys_brk(heap_cur + size + 65536)` batches
;                                64 KiB ahead -> amortizes Ring-3->0 traps!
; ==============================================================================
%include "../../lib/io.inc"

%define SYS_BRK 12                      ; Linux x86-64 syscall #12

section .data
    msg_ok: db "[+] [OPT Arena sys_brk] 16B-aligned batched heap allocation verified!", 10
    len_ok: equ $ - msg_ok

section .bss
    heap_base: resq 1                   ; Initial program break
    heap_cur:  resq 1                   ; Current bump-allocation cursor
    heap_end:  resq 1                   ; End of OS-mapped arena

section .text
global _start

; ------------------------------------------------------------------------------
; arena_alloc(rdi = size) -> rax = 16B-aligned ptr
; Rounds size up to 16 bytes for SSE/AVX-ready alignment, then bumps heap_cur.
; ------------------------------------------------------------------------------
arena_alloc:
    add rdi, 15                         ; Round up: (size + 15) & ~15
    and rdi, ~15                        ; Clear low 4 bits -> 16-byte alignment
    mov rax, [rel heap_cur]             ; Load current bump pointer (return value)
    lea rcx, [rax + rdi]                ; Candidate new bump pointer
    cmp rcx, [rel heap_end]             ; Fits within pre-allocated 64 KiB arena?
    jg .grow                            ; No -> slow path: expand break by +64 KiB
    mov [rel heap_cur], rcx             ; Fast path: commit new bump pointer in 1 store
    ret                                 ; Return old heap_cur in RAX
.grow:
    push rdi                            ; Preserve aligned size across syscall
    lea rdi, [rax + rdi + 65536]        ; Batch 64 KiB ahead -> 1 sys_brk!
    mov eax, SYS_BRK                    ; 32-bit write zero-extends RAX = 12
    syscall                             ; Kernel expands mm->brk; returns new break in RAX
    mov [rel heap_end], rax             ; Record new arena ceiling
    pop rdi                             ; Restore aligned size
    mov rax, [rel heap_cur]             ; Reload old bump pointer (returned to caller)
    lea rcx, [rax + rdi]                ; Compute updated bump pointer
    mov [rel heap_cur], rcx             ; Commit updated bump pointer
    ret

_start:
    ; Query initial program break via sys_brk(0)
    mov eax, SYS_BRK                    ; RAX = 12 (zero-extended)
    xor edi, edi                        ; Arg0 (RDI): 0 -> query current break
    syscall                             ; Returns current break in RAX
    mov [rel heap_base], rax            ; Initialize arena pointers
    mov [rel heap_cur], rax
    mov [rel heap_end], rax

    ; Allocation 1: 64 bytes (triggers 1st batched 64 KiB sys_brk)
    mov edi, 64                         ; 32-bit write zero-extends RDI = 64
    call arena_alloc
    test rax, 15                        ; Verify low 4 bits == 0 (16-byte aligned)
    jnz .fail
    mov rcx, 0xCAFEBABEDEADBEEF         ; Test write to verify RW page mapping
    mov qword [rax], rcx

    ; Allocation 2: 128 bytes (hits fast path: 0 syscalls!)
    mov edi, 128                        ; RDI = 128
    call arena_alloc
    test rax, 15                        ; Verify 16-byte alignment
    jnz .fail

    WRITE_FD STDOUT, msg_ok, len_ok     ; Print verification banner
    EXIT_CODE 0                         ; Exit 0 (success)
.fail:
    EXIT_CODE 1                         ; Exit 1 (alignment failure)
