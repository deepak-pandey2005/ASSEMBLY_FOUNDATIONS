; ==============================================================================
; projects/16_mini_elf_loader/mini_ld_unopt.asm
; Unoptimized Baseline: Pure x86-64 ELF64 Parser & In-Process PT_LOAD Mapper
; Validates Elf64_Ehdr, loops over Elf64_Phdr, maps PT_LOAD via sys_mmap,
; copies segment bytes byte-by-byte, and invokes e_entry -> expects return 42.
; ==============================================================================
%include "../common/io_helpers.inc"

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
    lea r12, [rel embedded_elf]
    cmp dword [r12], ELF_MAGIC
    jne .fail

    mov r13, [r12 + 24]                 ; e_entry
    mov r14, [r12 + 32]                 ; e_phoff
    movzx r15d, word [r12 + 56]         ; e_phnum

    ; Allocate RWX page
    mov eax, SYS_MMAP
    xor edi, edi
    mov esi, 4096
    mov edx, PROT_RWX
    mov r10d, MAP_ANON
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov rbx, rax                        ; base address

    ; Map PT_LOAD segments byte-by-byte
    lea rcx, [r12 + r14]
.ph_lp:
    test r15d, r15d
    jz .run_entry
    cmp dword [rcx], PT_LOAD
    jne .next_ph
    mov r8, [rcx + 8]                   ; p_offset
    mov r9, [rcx + 16]                  ; p_vaddr
    mov r10, [rcx + 32]                 ; p_filesz
    xor r11, r11
.cp_b:
    cmp r11, r10
    jge .next_ph
    mov al, [r12 + r8]
    mov [rbx + r9], al
    inc r8
    inc r9
    inc r11
    jmp .cp_b
.next_ph:
    add rcx, 56
    dec r15d
    jmp .ph_lp

.run_entry:
    lea rax, [rbx + r13]
    call rax
    cmp eax, 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
