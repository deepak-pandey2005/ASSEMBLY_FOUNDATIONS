; ==============================================================================
; projects/16_mini_elf_loader/mini_ld_opt.asm
; Optimized ELF64 Loader: AVX2 32-Byte Segment Copy + Direct e_entry Dispatch
; ==============================================================================
; Byte-by-Byte Elf64_Ehdr (64B) & Elf64_Phdr (56B):
;   Ehdr: [0..3] 7F 45 4C 46 | [16..17] e_type | [24..31] e_entry | [32..39] e_phoff
;         [56..57] e_phnum
;   Phdr: [0..3] p_type (1=PT_LOAD) | [8..15] p_offset | [16..23] p_vaddr | [32..39] p_filesz
;
; CPU EXECUTION & AVX2 ELF64 LOADER DIAGRAM:
; +--------------------------------------------------------------------------+
; | 1. PARSE Elf64_Ehdr -> r13=e_entry(120), r14=e_phoff(64), r15d=e_phnum(1)|
; | 2. SYS_MMAP(0, 4096, PROT_RWX=7, MAP_ANON=0x22) -> rbx = RWX base        |
; | 3. PT_LOAD MAPPER (.avx_cp):                                             |
; |      vmovdqu ymm0, [rsi] -> vmovdqu [rdi], ymm0 (32B chunks, 4x32B=128B) |
; |      rep movsb tail (<32B) -> vzeroupper                                 |
; | 4. DISPATCH: lea rax, [rbx + r13] -> call rax (executes B8 2A 00 00 00 C3|
; |              inside RWX page -> returns eax = 42!)                       |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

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
    lea r12, [rel embedded_elf]         ; r12 = pointer to embedded ELF64 image
    cmp dword [r12], ELF_MAGIC          ; verify 0x7F 'E' 'L' 'F' magic (sets ZF)
    jne .fail
    mov r13, [r12 + 24]                 ; r13 = e_entry (offset 120)
    mov r14, [r12 + 32]                 ; r14 = e_phoff (offset 64)
    movzx r15d, word [r12 + 56]         ; r15 = e_phnum (zero-extended)

    ; 32-bit writes (eax, edi, esi, edx, r10d, r9d) zero-extend upper 32 bits
    mov eax, SYS_MMAP                   ; rax = 9 (__NR_mmap)
    xor edi, edi                        ; addr = NULL
    mov esi, 4096                       ; len = 4KB page
    mov edx, PROT_RWX                   ; prot = PROT_READ | PROT_WRITE | PROT_EXEC
    mov r10d, MAP_ANON                  ; flags = MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1                          ; fd = -1
    xor r9d, r9d                        ; offset = 0
    syscall                             ; Ring-3 -> Ring-0; returns RWX VA in rax
    cmp rax, -4095                      ; check kernel error range [-4095, -1]
    jae .fail
    mov rbx, rax                        ; rbx = mapped RWX base address

    lea rcx, [r12 + r14]                ; rcx = pointer to Elf64_Phdr[0]
.ph_lp:
    test r15d, r15d                     ; remaining Phdr entries == 0?
    jz .run_entry
    cmp dword [rcx], PT_LOAD            ; p_type == 1 (PT_LOAD)?
    jne .next_ph
    mov rsi, r12
    add rsi, [rcx + 8]                  ; src = elf + p_offset
    mov rdi, rbx
    add rdi, [rcx + 16]                 ; dst = base + p_vaddr
    mov rdx, [rcx + 32]                 ; rdx = p_filesz
.avx_cp:
    cmp rdx, 32                         ; >= 32 bytes remaining?
    jl .tail_cp
    vmovdqu ymm0, [rsi]                 ; unaligned 256-bit load
    vmovdqu [rdi], ymm0                 ; unaligned 256-bit store into RWX page
    add rsi, 32
    add rdi, 32
    sub rdx, 32
    jmp .avx_cp
.tail_cp:
    test rdx, rdx
    jz .next_ph
    push rcx
    mov rcx, rdx
    rep movsb                           ; copy remaining <32 bytes
    pop rcx
.next_ph:
    add rcx, 56                         ; advance to next 56-byte Elf64_Phdr
    dec r15d
    jmp .ph_lp

.run_entry:
    vzeroupper                          ; clear upper YMM lanes before calling guest
    lea rax, [rbx + r13]                ; rax = base + e_entry
    call rax                            ; execute ELF payload inside RWX page
    cmp eax, 42                         ; expect return value 42
    jne .fail
    WRITE_FD STDOUT, msg_ok, len_ok
    EXIT_CODE 0
.fail:
    EXIT_CODE 1
