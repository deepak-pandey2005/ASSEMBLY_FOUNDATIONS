; ==============================================================================
; tutorials/27_minimal_elf_golfing/tiny_write_golf.asm
; Size-Golfed (<160B) Handcrafted ELF64 Executable: prints "OK\n" & exits 42!
; Assemble: nasm -f bin tiny_write_golf.asm -o tiny_write_golf && chmod +x tiny_write_golf
; ==============================================================================
;
; CPU & KERNEL EXECUTION VISUALIZATION (Handcrafted ELF64 + Dual Syscalls):
;
;   Virtual Memory Layout (Single PT_LOAD page at 0x400000, PF_R | PF_X):
;   +------------------+ 0x400000
;   | Elf64_Ehdr (64B) |  e_entry = _start (0x400078)
;   | Elf64_Phdr (56B) |  p_flags = 5 (R+X, W^X compliant, no write needed)
;   +------------------+ 0x400078 (_start)
;   | Code (22 bytes)  |  RIP-relative LEA loads msg address without 64-bit imm
;   | Data: "OK\n" (3B)|  0x4F, 0x4B, 0x0A
;   +------------------+ file_end
;
;   Register & Ring-3 <-> Ring-0 Dataflow:
;   [Entry: Linux execve() zeroes RAX, RDI, RDX]
;     |--> mov al, 1            -> RAX = 1  (sys_write)
;     |--> mov dil, 1           -> RDI = 1  (fd = stdout)
;     |--> lea rsi, [rel msg]   -> RSI = RIP + offset_to_msg (RIP-relative, 7B)
;     |--> mov dl, 3            -> RDX = 3  (byte count = "OK\n")
;     |--> syscall              -> Ring 0: sys_write(1, msg, 3) -> returns RAX = 3
;     |--> mov al, 60           -> RAX = 60 (sys_exit; upper 56 bits still 0!)
;     |--> mov dil, 42          -> RDI = 42 (exit code)
;     |--> syscall              -> Ring 0: sys_exit(42) -> process terminates
; ==============================================================================
BITS 64                                 ; Emit 64-bit x86-64 machine code
ORG 0x400000                            ; Virtual base address for non-PIE ELF64

ehdr:
    db 0x7F, "ELF", 2, 1, 1, 0          ; ELF magic + 64-bit (2), Little-Endian (1), v1 (1), SysV ABI (0)
    times 8 db 0                        ; EI_PAD: 8 zero bytes
    dw 2                                ; e_type: ET_EXEC (Executable file)
    dw 62                               ; e_machine: EM_X86_64 (62 = 0x3E)
    dd 1                                ; e_version: 1 (EV_CURRENT)
    dq _start                           ; e_entry: Initial RIP value set by kernel execve()
    dq phdr - $$                        ; e_phoff: Offset to Program Header table (64)
    dq 0                                ; e_shoff: No section headers (0)
    dd 0                                ; e_flags: 0
    dw 64                               ; e_ehsize: ELF header size (64 bytes)
    dw 56                               ; e_phentsize: Program header size (56 bytes)
    dw 1                                ; e_phnum: 1 Program Header
    dw 0, 0, 0                          ; e_shentsize, e_shnum, e_shstrndx (all 0)

phdr:
    dd 1                                ; p_type: PT_LOAD (Loadable segment)
    dd 5                                ; p_flags: PF_R(4) | PF_X(1) = 5 (Read + Execute, W^X safe)
    dq 0                                ; p_offset: Map from file offset 0
    dq $$                               ; p_vaddr: Virtual address = 0x400000
    dq $$                               ; p_paddr: Physical address = 0x400000
    dq file_end - $$                    ; p_filesz: Total file size in bytes
    dq file_end - $$                    ; p_memsz: Total memory footprint in bytes
    dq 0x1000                           ; p_align: 4 KiB page alignment

_start:
    ; --- Syscall 1: sys_write(fd=1, buf=msg, count=3) ---
    mov al, 1                           ; 2B: RAX[7:0] = 1 (sys_write); upper 56 bits = 0 from execve()
    mov dil, 1                          ; 3B: RDI[7:0] = 1 (stdout fd); upper 56 bits = 0
    lea rsi, [rel msg]                  ; 7B: RIP-relative addressing computes 64-bit VA of msg (no reloc)
    mov dl, 3                           ; 2B: RDX[7:0] = 3 bytes ("OK\n"); upper 56 bits = 0
    syscall                             ; 2B: Trap Ring 3 -> Ring 0; writes "OK\n", returns RAX = 3

    ; --- Syscall 2: sys_exit(status=42) ---
    ; Note: sys_write returned RAX = 3 (upper 56 bits are 0), so `mov al, 60` yields RAX = 60.
    mov al, 60                          ; 2B: RAX[7:0] = 60 (sys_exit)
    mov dil, 42                         ; 3B: RDI[7:0] = 42 (exit code)
    syscall                             ; 2B: Trap Ring 3 -> Ring 0; kernel terminates process with 42

msg: db "OK", 10                        ; 3-byte literal string: 'O', 'K', '\n' (0x0A)
file_end:                               ; End-of-file marker used to compute p_filesz/p_memsz
