; ==============================================================================
; Program: elf_inspector.asm
; Description: Inspects ELF magic numbers and validates 64-bit ELF format
; Architecture: x86-64 Linux
; Assembler: NASM
;
; ==============================================================================
; Equivalent C Code:
; ------------------------------------------------------------------------------
; #include <elf.h>
; #include <fcntl.h>
; #include <unistd.h>
; #include <stdio.h>
;
; int main(void) {
;     // 1. Open current executable via /proc/self/exe
;     int fd = open("/proc/self/exe", O_RDONLY);
;     if (fd < 0) return 1;
;
;     // 2. Read 64-byte ELF header (Elf64_Ehdr)
;     Elf64_Ehdr ehdr;
;     if (read(fd, &ehdr, sizeof(ehdr)) != sizeof(ehdr)) return 1;
;     close(fd);
;
;     // 3. Verify ELF magic: 0x7F, 'E', 'L', 'F'
;     if (*(uint32_t *)ehdr.e_ident != 0x464C457F) return 1;
;     write(STDOUT_FILENO, "[+] ELF Magic Bytes: 0x7F 'E' 'L' 'F'\n", 38);
;
;     // 4. Verify 64-bit (EI_CLASS == 2) and Little-Endian (EI_DATA == 1)
;     if (ehdr.e_ident[EI_CLASS] != ELFCLASS64 || ehdr.e_ident[EI_DATA] != ELFDATA2LSB) {
;         return 1;
;     }
;
;     write(STDOUT_FILENO, "[+] Valid 64-bit Little-Endian ELF Binary Verified!\n", 52);
;     _exit(0);
; }
; ==============================================================================
;
; CPU EXECUTION VISUAL (ELF64 Header Memory Layout & Syscall Inspection Flow):
; ------------------------------------------------------------------------------
;   User Space (Ring 3)                            Linux Kernel VFS (Ring 0)
;   +-------------------------------+              +---------------------------+
;   | sys_open("/proc/self/exe", 0) |--syscall---->| Resolves symlink to own   |
;   |   RAX=2, RDI=ptr, RSI=0       |<--RAX = fd---| ELF binary on disk/mem    |
;   |                               |              +---------------------------+
;   | sys_read(fd, elf_header, 64)  |--syscall---->| Copies 64B Elf64_Ehdr     |
;   +-------------------------------+              +---------------------------+
;          |
;          v   [elf_header] in .bss (64 bytes, Little-Endian x86-64):
;   +------+------+------+------+------+------+------+-----------------------+
;   | 0x7F | 'E'  | 'L'  | 'F'  | 0x02 | 0x01 | ...  | e_type, e_machine ... |
;   | [0]  | [1]  | [2]  | [3]  | [4]  | [5]  |      | [6..63]               |
;   +------+------+------+------+------+------+------+-----------------------+
;     \_________  _____________/   |      |
;               \/                 |      +--> EI_DATA  (1 = ELFDATA2LSB)
;    DWORD [elf_header+0]          +---------> EI_CLASS (2 = ELFCLASS64)
;    == 0x464C457F (LSB first!)
;
;   Validation Pipeline:
;   cmp dword [elf_header], 0x464C457F -> jne .error -> sys_write(msg_magic)
;   cmp byte  [elf_header+4], 2        -> jne .error
;   cmp byte  [elf_header+5], 1        -> jne .error -> sys_write(msg_valid)
;   -> sys_close(fd) -> sys_exit(0)
; ==============================================================================

section .data
    filename: db "/proc/self/exe", 0    ; Linux procfs magic symlink to current process executable

    msg_valid: db "[+] Valid 64-bit Little-Endian ELF Binary Verified!", 10
    len_valid: equ $ - msg_valid

    msg_magic: db "[+] ELF Magic Bytes: 0x7F 'E' 'L' 'F'", 10
    len_magic: equ $ - msg_magic

section .bss
    fd:         resq 1                  ; 64-bit storage for file descriptor returned by sys_open
    elf_header: resb 64                 ; 64-byte buffer for Elf64_Ehdr

section .text
global _start

_start:
    ; --------------------------------------------------------------------------
    ; 1. Open /proc/self/exe
    ; C equivalent: int fd = open("/proc/self/exe", O_RDONLY);
    ; --------------------------------------------------------------------------
    mov rax, 2                          ; RAX = 2 (sys_open)
    lea rdi, [filename]                 ; RDI = pathname ("/proc/self/exe")
    xor rsi, rsi                        ; RSI = 0 (O_RDONLY)
    xor rdx, rdx                        ; RDX = 0 (mode unused when not creating)
    syscall                             ; Ring-3 -> Ring-0; returns fd in RAX (or -errno if < 0)

    cmp rax, 0                          ; Signed compare (RAX - 0); updates SF, OF, ZF
    jl .error                           ; Branch if SF != OF (RAX < 0, open failed)
    mov [fd], rax                       ; Store opened file descriptor into BSS [fd]

    ; --------------------------------------------------------------------------
    ; 2. Read first 64 bytes (Elf64_Ehdr)
    ; C equivalent: read(fd, &ehdr, 64);
    ; --------------------------------------------------------------------------
    mov rax, 0                          ; RAX = 0 (sys_read)
    mov rdi, [fd]                       ; RDI = fd loaded from memory
    lea rsi, [elf_header]               ; RSI = destination buffer address
    mov rdx, 64                         ; RDX = 64 bytes (sizeof(Elf64_Ehdr))
    syscall                             ; Ring-3 -> Ring-0; fills [elf_header] with 64 bytes

    ; --------------------------------------------------------------------------
    ; 3. Verify ELF Magic Bytes: 0x7F, 'E', 'L', 'F' (0x464C457F little-endian)
    ;    Memory bytes [0x7F, 0x45, 0x4C, 0x46] form 32-bit LE word 0x464C457F.
    ; C equivalent: if (*(uint32_t*)ehdr.e_ident != 0x464C457F) goto error;
    ; --------------------------------------------------------------------------
    cmp dword [elf_header], 0x464C457F  ; Compare 32-bit word at [elf_header] with ELF magic
    jne .error                          ; Branch if ZF == 0 (not an ELF file)

    ; Print Magic Verified
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_magic]                ; RSI = buffer pointer
    mov rdx, len_magic                  ; RDX = byte count
    syscall                             ; Ring-3 -> Ring-0 kernel transition

    ; --------------------------------------------------------------------------
    ; 4. Verify 64-bit (byte 4 == 2) and Little-Endian (byte 5 == 1)
    ; C equivalent:
    ;   if (ehdr.e_ident[EI_CLASS] != 2 || ehdr.e_ident[EI_DATA] != 1) goto error;
    ; --------------------------------------------------------------------------
    cmp byte [elf_header + 4], 2        ; Check e_ident[EI_CLASS]: 2 = ELFCLASS64 (64-bit)
    jne .error                          ; Branch if ZF == 0
    cmp byte [elf_header + 5], 1        ; Check e_ident[EI_DATA]: 1 = ELFDATA2LSB (little-endian)
    jne .error                          ; Branch if ZF == 0

    ; Print 64-bit ELF Validated
    mov rax, 1                          ; RAX = 1 (sys_write)
    mov rdi, 1                          ; RDI = 1 (STDOUT_FILENO)
    lea rsi, [msg_valid]                ; RSI = buffer pointer
    mov rdx, len_valid                  ; RDX = byte count
    syscall                             ; Ring-3 -> Ring-0 kernel transition

    ; Close file descriptor cleanly
    mov rax, 3                          ; RAX = 3 (sys_close)
    mov rdi, [fd]                       ; RDI = fd
    syscall                             ; Release kernel file table entry

    ; Exit cleanly with status 0
    mov rax, 60                         ; RAX = 60 (sys_exit)
    xor rdi, rdi                        ; RDI = 0 (exit code 0)
    syscall                             ; Terminate process

.error:
    mov rax, 60                         ; RAX = 60 (sys_exit)
    mov rdi, 1                          ; RDI = 1 (error exit code 1)
    syscall                             ; Terminate process
