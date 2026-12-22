; ==============================================================================
; projects/16_mini_elf_loader/mini_ld_unopt.asm
; Unoptimized Baseline: Pure x86-64 ELF64 Parser & In-Process PT_LOAD Mapper
; Validates Elf64_Ehdr, loops over Elf64_Phdr, maps PT_LOAD via sys_mmap,
; copies segment bytes byte-by-byte, and invokes e_entry -> expects return 42.
;
; CPU EXECUTION & SCALAR ELF64 LOADER DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. PARSE Elf64_Ehdr -> r13=e_entry(120), r14=e_phoff(64), r15d=e_phnum(1)|
; | 2. SYS_MMAP(0, 4096, PROT_RWX=7, MAP_ANON=0x22) -> rbx = RWX base        |
; | 3. SCALAR PT_LOAD COPY (.cp_b):                                          |
; |      1 byte per iteration: mov al, [r12+r8] -> mov [rbx+r9], al          |
; | 4. DISPATCH: lea rax, [rbx + r13] -> call rax -> cmp eax, 42             |
; +--------------------------------------------------------------------------+
; ==============================================================================
%include "../../lib/io.inc"

%define ELF_MAGIC  0x464C457F           ; "\x7FELF"
%define PT_LOAD    1
%define PROT_RWX   7
%define MAP_ANON   0x22

section .data
    ; Embedded minimal PIC ELF64 object (Ehdr 64B + Phdr 56B + Code 8B = 128B)
    ; Payload code at offset 120: mov eax, 42 (B8 2A 00 00 00); ret (C3)
    align 16
    embedded_elf:
        ; Elf64_Ehdr (64 bytes)
        db 0x7F, 'E', 'L', 'F', 2, 1, 1, 0, 0,0,0,0,0,0,0,0
        dw 3                            ; e_type = ET_DYN (PIE)
        dw 62                           ; e_machine = EM_X86_64
        dd 1                            ; e_version
        dq 120                          ; e_entry (relative offset 120)
        dq 64                           ; e_phoff
        dq 0                            ; e_shoff
        dd 0                            ; e_flags
        dw 64                           ; e_ehsize
        dw 56                           ; e_phentsize
        dw 1                            ; e_phnum
        dw 0, 0, 0
        ; Elf64_Phdr[0] (56 bytes)
        dd PT_LOAD                      ; p_type
        dd 7                            ; p_flags = PF_R | PF_W | PF_X
        dq 0                            ; p_offset
        dq 0                            ; p_vaddr
        dq 0                            ; p_paddr
        dq 128                          ; p_filesz
        dq 128                          ; p_memsz
        dq 4096                         ; p_align
        ; Code at offset 120: mov eax, 42; ret
        db 0xB8, 42, 0, 0, 0, 0xC3, 0x90, 0x90

    msg_ok: db "[+] [UNOPT Mini-LD] Loaded ELF64 PT_LOAD & invoked e_entry -> 42!", 10
    len_ok: equ $ - msg_ok

section .text
global _start
_start:
    lea r12, [rel embedded_elf]         ; r12 = pointer to embedded ELF64 image
    cmp dword [r12], ELF_MAGIC          ; verify 0x7F 'E' 'L' 'F' magic (sets ZF)
    jne .fail

    mov r13, [r12 + 24]                 ; r13 = e_entry (120)
    mov r14, [r12 + 32]                 ; r14 = e_phoff (64)
    movzx r15d, word [r12 + 56]         ; r15 = e_phnum (1, zero-extended)

    ; Allocate RWX page via SYS_MMAP(9)
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 4096
    mov edx, PROT_RWX
    mov r10d, MAP_ANON
    mov r8, -1
    xor r9d, r9d
    syscall                             ; Ring-3 -> Ring-0
    cmp rax, -4095                      ; unsigned >= -4095u indicates -errno
    jae .fail
    mov rbx, rax                        ; rbx = mapped RWX base address

    ; Map PT_LOAD segments byte-by-byte
    lea rcx, [r12 + r14]                ; rcx = Elf64_Phdr[0]
.ph_lp:
    test r15d, r15d                     ; remaining Phdr entries == 0?
    jz .run_entry
    cmp dword [rcx], PT_LOAD            ; p_type == 1 (PT_LOAD)?
    jne .next_ph
    mov r8, [rcx + 8]                   ; r8 = p_offset
    mov r9, [rcx + 16]                  ; r9 = p_vaddr
    mov r10, [rcx + 32]                 ; r10 = p_filesz
    xor r11, r11                        ; r11 = byte counter
.cp_b:
    cmp r11, r10                        ; copied all p_filesz bytes?
    jge .next_ph
    mov al, [r12 + r8]                  ; load 1 byte from ELF image
    mov [rbx + r9], al                  ; store 1 byte into RWX page
    inc r8
    inc r9
    inc r11
    jmp .cp_b
.next_ph:
    add rcx, 56                         ; advance to next 56B Elf64_Phdr
    dec r15d
    jmp .ph_lp

.run_entry:
    lea rax, [rbx + r13]                ; rax = base + e_entry
    call rax                            ; execute ELF payload in RWX page
    cmp eax, 42                         ; expect return value 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
