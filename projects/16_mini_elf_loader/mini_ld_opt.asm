; ==============================================================================
; projects/16_mini_elf_loader/mini_ld_opt.asm
; Optimized ELF64 Loader: AVX2 32-Byte Segment Copy + Direct e_entry Dispatch
; ==============================================================================
; Byte-by-Byte Elf64_Ehdr (64B) & Elf64_Phdr (56B):
;   Ehdr: [0..3] 7F 45 4C 46 | [16..17] e_type | [24..31] e_entry | [32..39] e_phoff
;         [56..57] e_phnum
;   Phdr: [0..3] p_type (1=PT_LOAD) | [8..15] p_offset | [16..23] p_vaddr | [32..39] p_filesz
; ==============================================================================
%include "../common/io_helpers.inc"

%define ELF_MAGIC  0x464C457F
%define PT_LOAD    1
%define PROT_RWX   7
%define MAP_ANON   0x22

section .data
    align 32
    embedded_elf:
        db 0x7F, 'E', 'L', 'F', 2, 1, 1, 0, 0,0,0,0,0,0,0,0
        dw 3, 62
        dd 1
        dq 120, 64, 0
        dd 0
        dw 64, 56, 1, 0, 0, 0
        dd PT_LOAD, 7
        dq 0, 0, 0, 128, 128, 4096
        db 0xB8, 42, 0, 0, 0, 0xC3, 0x90, 0x90

    msg_ok: db "[+] [OPT AVX2 Mini-LD] Mapped ELF64 PT_LOAD & invoked e_entry -> 42!", 10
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
    mov rbx, rax

    lea rcx, [r12 + r14]
.ph_lp:
    test r15d, r15d
    jz .run_entry
    cmp dword [rcx], PT_LOAD
    jne .next_ph
    mov rsi, r12
    add rsi, [rcx + 8]                  ; src = elf + p_offset
    mov rdi, rbx
    add rdi, [rcx + 16]                 ; dst = base + p_vaddr
    mov rdx, [rcx + 32]                 ; p_filesz
.avx_cp:
    cmp rdx, 32
    jl .tail_cp
    vmovdqu ymm0, [rsi]
    vmovdqu [rdi], ymm0
    add rsi, 32
    add rdi, 32
    sub rdx, 32
    jmp .avx_cp
.tail_cp:
    test rdx, rdx
    jz .next_ph
    push rcx
    mov rcx, rdx
    rep movsb
    pop rcx
.next_ph:
    add rcx, 56
    dec r15d
    jmp .ph_lp

.run_entry:
    vzeroupper
    lea rax, [rbx + r13]
    call rax
    cmp eax, 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
