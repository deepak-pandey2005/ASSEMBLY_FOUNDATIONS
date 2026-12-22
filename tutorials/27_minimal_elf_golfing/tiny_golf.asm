; ==============================================================================
; Program: tiny_golf.asm
; Description: Handcrafted minimal 64-bit Linux ELF executable (~127 bytes)
; Architecture: x86-64 Linux
; Assembler: NASM (Raw Binary output: `nasm -f bin tiny_golf.asm -o tiny_golf`)
;
; ==============================================================================
; Equivalent C Representation:
; ------------------------------------------------------------------------------
; #include <unistd.h>
;
; int main(void) {
;     _exit(42);
; }
;
; // Note: In C with glibc, the resulting linked executable is typically ~16,000 bytes.
; // In raw handcrafted NASM binary mode, we manually pack the 64-byte ELF header
; // and 56-byte Program Header directly with 7 bytes of machine instructions,
; // producing a fully compliant 127-byte executable that returns code 42!
; ==============================================================================
;
; CPU & KERNEL EXECUTION VISUALIZATION (Handcrafted ELF64 + Ring-3 -> Ring-0):
;
;   File on Disk (127 bytes)             Virtual Memory (mapped at 0x400000)
;   +---------------------------+ 0x00   +-----------------------------------+ 0x400000
;   | Elf64_Ehdr (64 bytes)     | -----> | e_entry = _start (0x400078)       |
;   |   e_phoff = 64 (0x40)     |        | e_phnum = 1                       |
;   +---------------------------+ 0x40   +-----------------------------------+ 0x400040
;   | Elf64_Phdr (56 bytes)     | -----> | PT_LOAD: vaddr=0x400000, RWX      |
;   |   filesz = memsz = 127    |        | Kernel maps page 0x400000..+127B  |
;   +---------------------------+ 0x78   +-----------------------------------+ 0x400078
;   | Machine Code (7 bytes)    | -----> | RIP = _start (execve transfers    |
;   |   B0 3C    mov al, 60     |        | control with RAX=RDI=0 at entry)  |
;   |   40 B7 2A mov dil, 42    |        +-----------------------------------+
;   |   0F 05    syscall        |
;   +---------------------------+ 0x7F
;
;   CPU Execution Pipeline & Ring Transition:
;   +-----------------------------------------------------------------------+
;   | 1. mov al, 60   : Writes low 8 bits of RAX (upper 56 bits are 0 from  |
;   |                   kernel execve() register sanitization) -> RAX = 60  |
;   | 2. mov dil, 42  : Writes low 8 bits of RDI (REX prefix 0x40 selects   |
;   |                   DIL instead of BH; upper 56 bits = 0)  -> RDI = 42  |
;   | 3. syscall      : Saves RIP->RCX, RFLAGS->R11; CPL=3 -> CPL=0 (Ring 0)|
;   |                   Kernel sys_exit(42) terminates process, returns 42  |
;   +-----------------------------------------------------------------------+
; ==============================================================================

BITS 64                                 ; Emit 64-bit x86-64 machine code
org 0x400000                            ; Base virtual address (standard non-PIE Linux x86-64 load addr)

; ------------------------------------------------------------------------------
; 1. ELF-64 HEADER (Elf64_Ehdr - 64 bytes)
;    The Linux kernel binfmt_elf loader reads this exact 64-byte struct at offset 0.
; ------------------------------------------------------------------------------
ehdr:
    db 0x7F, "ELF"                      ; e_ident[EI_MAG0..3]: ELF magic number (0x7F 'E' 'L' 'F')
    db 2                                ; EI_CLASS: 2 = ELFCLASS64 (64-bit object)
    db 1                                ; EI_DATA: 1 = ELFDATA2LSB (Little-endian byte order)
    db 1                                ; EI_VERSION: 1 = EV_CURRENT
    db 0                                ; EI_OSABI: 0 = ELFOSABI_NONE (System V ABI)
    dq 0                                ; EI_PAD (8 bytes): zero padding to byte 16

    dw 2                                ; e_type: ET_EXEC (2 = statically positioned executable)
    dw 0x3E                             ; e_machine: EM_X86_64 (62 / 0x3E = AMD64 / x86-64)
    dd 1                                ; e_version: 1 = EV_CURRENT
    dq _start                           ; e_entry: Virtual address where kernel sets RIP on execve()
    dq phdr - $$                        ; e_phoff: File offset of Program Header table (64 bytes)
    dq 0                                ; e_shoff: Section header table offset (0 = none; runtime ignores sections)
    dd 0                                ; e_flags: Processor-specific flags (0 for x86-64)
    dw 64                               ; e_ehsize: Size of this ELF header (64 bytes)
    dw 56                               ; e_phentsize: Size of one Program Header entry (56 bytes)
    dw 1                                ; e_phnum: Number of Program Header entries (1 PT_LOAD segment)
    dw 0                                ; e_shentsize: Section header entry size (unused)
    dw 0                                ; e_shnum: Number of section headers (0)
    dw 0                                ; e_shstrndx: Section name string table index (0)

; ------------------------------------------------------------------------------
; 2. PROGRAM HEADER (Elf64_Phdr - 56 bytes)
;    Instructs the kernel's virtual memory manager (VMM) to mmap() the file.
; ------------------------------------------------------------------------------
phdr:
    dd 1                                ; p_type: PT_LOAD (1 = Loadable memory segment)
    dd 7                                ; p_flags: PF_R(4) | PF_W(2) | PF_X(1) = 7 (Read, Write, Execute)
    dq 0                                ; p_offset: File offset to start mapping from (byte 0, includes headers)
    dq 0x400000                         ; p_vaddr: Target virtual address in process address space
    dq 0x400000                         ; p_paddr: Physical address (ignored on Linux user-space, matches vaddr)
    dq file_end - $$                    ; p_filesz: Bytes to copy from file into memory (127 bytes)
    dq file_end - $$                    ; p_memsz: Bytes occupied in virtual memory (127 bytes, rounded up to page)
    dq 0x1000                           ; p_align: 4096-byte (0x1000) page alignment requirement

; ------------------------------------------------------------------------------
; 3. EXECUTABLE MACHINE CODE (7 bytes total)
; C equivalent: _exit(42);
; Note on 8-bit register writes: On x86-64, writing AL/DIL does NOT zero-extend
; the upper 56 bits of RAX/RDI (unlike 32-bit EAX/EDI writes). This golf trick
; relies on the Linux kernel zeroing all general-purpose registers before
; transferring control to e_entry in a fresh process.
; ------------------------------------------------------------------------------
_start:
    ; sys_exit(42) -> syscall #60, arg0 (RDI) = 42
    mov al, 60                          ; 2 bytes (B0 3C): RAX[7:0] = 60 (sys_exit); RAX[63:8] remains 0 from execve
    mov dil, 42                         ; 3 bytes (40 B7 2A): RDI[7:0] = 42 (exit status); RDI[63:8] remains 0
    syscall                             ; 2 bytes (0F 05): CPL 3 -> CPL 0 trap; kernel exits process with code 42

file_end:
