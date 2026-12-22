; ==============================================================================
; Program: mmap_allocator.asm
; Description: Custom dynamic memory allocation and deallocation using raw mmap/munmap
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; CPU Execution Visual — Virtual Memory Mapping (sys_mmap) & Little-Endian Write:
;
;   ┌─────────────────────────────────────────────────────────────────────────┐
;   │ [Ring 3] RAX=9, RDI=0, RSI=4096, RDX=3(RW), R10=0x22(PRIV|ANON), R8=-1  │
;   │        │                                                                │
;   │        ▼  syscall (Ring-3 -> Ring-0: Linux VMA + page-table allocation) │
;   │ RAX = virtual address of fresh 4KB zeroed page ──> [allocated_ptr]      │
;   │        │                                                                │
;   │        ▼  Little-Endian Store to Mapped Page:                           │
;   │ mov dword [rbx], 0x41424344 ──> [0]='D', [1]='C', [2]='B', [3]='A'      │
;   │ mov word  [rbx+4], 0x0A21   ──> [4]='!', [5]='\n'                       │
;   │        │                                                                │
;   │        ├──> sys_write(1, ptr, 6)  ──> prints "DCBA!\n"                  │
;   │        └──> sys_munmap(ptr, 4096) ──> unmaps VMA & shoots down TLB      │
;   └─────────────────────────────────────────────────────────────────────────┘
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <sys/mman.h>
; #include <unistd.h>
; #include <string.h>
;
; int main(void) {
;     // 1. Allocate 1 page (4096 bytes) anonymous memory
;     void *ptr = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
;                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
;     if (ptr == MAP_FAILED) {
;         write(STDERR_FILENO, "Error during mmap!\n", 19);
;         _exit(1);
;     }
;
;     write(STDOUT_FILENO, "[+] Successfully mapped 4096 bytes via sys_mmap!\n", 50);
;
;     // 2. Write and read data
;     char *buf = (char *)ptr;
;     memcpy(buf, "DCBA!\n", 6);
;     write(STDOUT_FILENO, ptr, 6);
;
;     // 3. Deallocate memory
;     munmap(ptr, 4096);
;     write(STDOUT_FILENO, "[+] Successfully unmapped memory via sys_munmap!\n", 50);
;
;     _exit(0);
; }
; ==============================================================================

section .data
    msg_alloc: db "[+] Successfully mapped 4096 bytes via sys_mmap!", 10
    len_alloc: equ $ - msg_alloc

    msg_freed: db "[+] Successfully unmapped memory via sys_munmap!", 10
    len_freed: equ $ - msg_freed

section .bss
    allocated_ptr: resq 1

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. ALLOCATE 1 PAGE (4096 BYTES) ANONYMOUS MEMORY
    ; C equivalent:
    ;   void *ptr = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
    ;                    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    ;
    ; Syscall argument registers:
    ;   rax = 9 (SYS_mmap)
    ;   rdi = addr (NULL: 0)
    ;   rsi = length (4096)
    ;   rdx = prot (PROT_READ(1) | PROT_WRITE(2) = 3)
    ;   r10 = flags (MAP_PRIVATE(0x02) | MAP_ANONYMOUS(0x20) = 0x22 / 34)
    ;   r8  = fd (-1)
    ;   r9  = offset (0)
    ; --------------------------------------------------------------------------
    mov rax, 9                  ; RAX = SYS_mmap (9)
    xor rdi, rdi                ; RDI = NULL (0: kernel chooses virtual address)
    mov rsi, 4096               ; RSI = 4096 bytes (1 x86-64 4KB page)
    mov rdx, 3                  ; RDX = PROT_READ(1) | PROT_WRITE(2)
    mov r10, 34                 ; R10 = MAP_PRIVATE(2) | MAP_ANONYMOUS(0x20) (note: R10, not RCX!)
    mov r8, -1                  ; R8  = -1 (no file descriptor)
    xor r9, r9                  ; R9  = 0 (page offset)
    syscall                     ; Ring-3 -> Ring-0: allocates VMA; returns addr or -errno in RAX

    ; Check if mmap failed (RAX < 0)
    cmp rax, 0                  ; Virtual sub (RAX - 0): sets SF=1 if -errno (fuses with jl)
    jl  .error                  ; Signed < 0: branch to failure exit

    mov [allocated_ptr], rax    ; Save mapped page base address -> .bss[allocated_ptr]

    ; Print allocation success message
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, msg_alloc          ; RSI = &msg_alloc[0]
    mov rdx, len_alloc          ; RDX = 50 bytes
    syscall                     ; Ring-3 -> Ring-0: writes confirmation to stdout

    ; --------------------------------------------------------------------------
    ; 2. WRITE AND READ DATA IN THE DYNAMICALLY ALLOCATED MEMORY
    ; C equivalent:
    ;   char *buf = (char *)ptr;
    ;   *(uint32_t *)buf = 0x41424344; // "DCBA"
    ;   *(uint16_t *)(buf + 4) = 0x0A21; // "!\n"
    ;   write(1, ptr, 6);
    ; --------------------------------------------------------------------------
    mov rbx, [allocated_ptr]    ; RBX = base virtual address of mapped 4KB page
    mov dword [rbx], 0x41424344 ; 32-bit store (LSB first): bytes 'D','C','B','A' (page fault on 1st write!)
    mov word [rbx + 4], 0x0A21  ; 16-bit store (LSB first): bytes '!','\n'

    ; Write the data from the mmap page to stdout
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, [allocated_ptr]    ; RSI = pointer to mapped page
    mov rdx, 6                  ; RDX = 6 bytes ("DCBA!\n")
    syscall                     ; Ring-3 -> Ring-0: writes "DCBA!\n" to stdout

    ; --------------------------------------------------------------------------
    ; 3. DEALLOCATE MEMORY: sys_munmap(allocated_ptr, 4096)
    ; C equivalent:
    ;   munmap(ptr, 4096);
    ; --------------------------------------------------------------------------
    mov rax, 11                 ; RAX = SYS_munmap (11)
    mov rdi, [allocated_ptr]    ; RDI = page-aligned base pointer to unmap
    mov rsi, 4096               ; RSI = length (4096 bytes)
    syscall                     ; Ring-3 -> Ring-0: removes VMA & invalidates TLB

    ; Print freed confirmation
    mov rax, 1                  ; RAX = SYS_write (1)
    mov rdi, 1                  ; RDI = STDOUT_FILENO (1)
    mov rsi, msg_freed          ; RSI = &msg_freed[0]
    mov rdx, len_freed          ; RDX = 50 bytes
    syscall                     ; Ring-3 -> Ring-0: writes unmap confirmation

    ; Clean exit
    mov rax, 60                 ; RAX = SYS_exit (60)
    xor rdi, rdi                ; RDI = 0 (status = 0)
    syscall                     ; Ring-3 -> Ring-0: _exit(0)

.error:
    mov rax, 60                 ; RAX = SYS_exit (60)
    mov rdi, 1                  ; RDI = 1 (exit status 1 on mmap failure)
    syscall                     ; Ring-3 -> Ring-0: _exit(1)
