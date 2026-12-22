; ==============================================================================
; projects/16_mini_elf_loader/mini_ld_dyn.asm
; External ELF64 Loader (ET_EXEC / ET_DYN PIE):
;   - Opens & reads external ELF64 file from disk (argv[1])
;   - Maps all PT_LOAD segments into RWX memory (AVX2 copy + .bss zero)
;   - Parses PT_DYNAMIC -> DT_RELA/DT_RELASZ -> applies R_X86_64_RELATIVE (8)
;   - Sets up initial Linux stack (argc=1, argv[0], NULL, envp=NULL, AT_NULL)
;   - Transfers control directly to load_base + e_entry!
; ==============================================================================
;
; CPU EXECUTION & DYNAMIC ELF64 LOADER PIPELINE:
; +--------------------------------------------------------------------------+
; | 1. READ ELF64 FROM DISK                                                  |
; |    SYS_OPEN(argv[1]) -> SYS_FSTAT(st_size -> r15)                        |
; |    -> SYS_MMAP(r15, RW) -> rbx | SYS_READ(fd, rbx, r15) -> SYS_CLOSE     |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 2. PARSE Elf64_Ehdr & SCAN Elf64_Phdr (.scan_sz -> .alloc_img)           |
; |    Verify 0x7F"ELF", EI_CLASS=2 (64-bit), e_machine=62 (x86-64)          |
; |    Compute max(p_vaddr + p_memsz) across PT_LOAD -> page-align ->        |
; |    SYS_MMAP(RWX) -> rbp = load_base                                      |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 3. MAP PT_LOAD (AVX2) & APPLY R_X86_64_RELATIVE (.apply_relocs)          |
; |    vmovdqu ymm0, [rsi] -> vmovdqu [rdi], ymm0 (32B copy + rep movsb tail)|
; |    Walk PT_DYNAMIC -> DT_RELA (r8), DT_RELASZ (r9)                       |
; |    For each Elf64_Rela (24B) where type==8: *(rbp+r_offset) = rbp+addend |
; +--------------------------------------------------------------------------+
;                                      |
;                                      v
; +--------------------------------------------------------------------------+
; | 4. SYNTHESIZE LINUX STACK & JUMP TO GUEST ENTRY                          |
; |    and rsp, ~15; sub rsp, 48 -> [argc=1 | argv[0] | 0 | envp=0 | AT_NULL]|
; |    vzeroupper -> jmp (rbp + e_entry)  [Control transfers to guest ELF!]  |
; +--------------------------------------------------------------------------+
%include "../../lib/io.inc"

%define SYS_FSTAT        5
%define ELF_MAGIC        0x464C457F
%define PT_LOAD          1
%define PT_DYNAMIC       2
%define DT_NULL          0
%define DT_RELA          7
%define DT_RELASZ        8
%define R_X86_64_REL     8
%define PROT_RWX         7
%define MAP_ANON         0x22

section .data
    msg_load: db "[+] [mini_ld_dyn] Loading external ELF64 & applying R_X86_64_RELATIVE...", 10
    len_load: equ $ - msg_load

section .bss
    stat_buf: resb 144
    file_buf: resq 1
    file_sz:  resq 1

section .text
global _start

_start:
    mov r12, [rsp]                      ; argc
    cmp r12, 2
    jl .fail
    mov r13, [rsp + 16]                 ; argv[1] = guest ELF path

    ; Open & stat guest ELF
    mov eax, SYS_OPEN
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    syscall
    test eax, eax
    js .fail
    mov r14d, eax                       ; fd

    mov eax, SYS_FSTAT
    mov edi, r14d
    lea rsi, [rel stat_buf]
    syscall
    mov r15, [rel stat_buf + 48]        ; st_size
    mov [rel file_sz], r15

    ; Allocate file_buf via mmap
    mov eax, SYS_MMAP
    xor edi, edi
    mov rsi, r15
    mov edx, 3                          ; PROT_READ | PROT_WRITE
    mov r10d, MAP_ANON
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov [rel file_buf], rax
    mov rbx, rax                        ; rbx = raw ELF file ptr

    mov eax, SYS_READ
    mov edi, r14d
    mov rsi, rbx
    mov rdx, r15
    syscall
    mov eax, SYS_CLOSE
    mov edi, r14d
    syscall

    ; Validate ELF64 header
    cmp dword [rbx], ELF_MAGIC
    jne .fail
    cmp byte [rbx + 4], 2               ; EI_CLASS = ELFCLASS64
    jne .fail
    cmp word [rbx + 18], 62             ; e_machine = EM_X86_64
    jne .fail

    mov r12, [rbx + 24]                 ; e_entry
    mov r14, [rbx + 32]                 ; e_phoff
    movzx r15d, word [rbx + 56]         ; e_phnum

    ; Compute max virtual end across all PT_LOAD segments
    xor r8, r8                          ; max_vaddr_end
    lea rcx, [rbx + r14]
    mov edx, r15d
.scan_sz:
    test edx, edx
    jz .alloc_img
    cmp dword [rcx], PT_LOAD
    jne .next_sz
    mov rax, [rcx + 16]                 ; p_vaddr
    add rax, [rcx + 40]                 ; + p_memsz
    cmp rax, r8
    cmovg r8, rax
.next_sz:
    add rcx, 56
    dec edx
    jmp .scan_sz

.alloc_img:
    add r8, 4095
    and r8, ~4095
    mov eax, SYS_MMAP
    xor edi, edi
    mov rsi, r8
    mov edx, PROT_RWX
    mov r10d, MAP_ANON
    mov r8, -1
    xor r9d, r9d
    syscall
    cmp rax, -4095
    jae .fail
    mov rbp, rax                        ; rbp = load_base (for ET_DYN)

    ; Zero entire image & map each PT_LOAD segment
    lea rcx, [rbx + r14]
    mov edx, r15d
    xor r9, r9                          ; PT_DYNAMIC vaddr (if any)
.map_ph:
    test edx, edx
    jz .apply_relocs
    cmp dword [rcx], PT_DYNAMIC
    jne .chk_load
    mov r9, [rcx + 16]                  ; p_vaddr of PT_DYNAMIC
    jmp .next_ph
.chk_load:
    cmp dword [rcx], PT_LOAD
    jne .next_ph

    mov rsi, rbx
    add rsi, [rcx + 8]                  ; src = file_buf + p_offset
    mov rdi, rbp
    add rdi, [rcx + 16]                 ; dst = load_base + p_vaddr
    mov r8, [rcx + 32]                  ; p_filesz
.avx_cp:
    cmp r8, 32
    jl .tail_cp
    vmovdqu ymm0, [rsi]
    vmovdqu [rdi], ymm0
    add rsi, 32
    add rdi, 32
    sub r8, 32
    jmp .avx_cp
.tail_cp:
    test r8, r8
    jz .next_ph
    push rcx
    mov rcx, r8
    rep movsb
    pop rcx
.next_ph:
    add rcx, 56
    dec edx
    jmp .map_ph

.apply_relocs:
    test r9, r9
    jz .jump_entry
    lea rsi, [rbp + r9]                 ; dynamic table in memory
    xor r8, r8                          ; DT_RELA ptr
    xor r9, r9                          ; DT_RELASZ
.dyn_lp:
    mov rax, [rsi]
    test rax, rax                       ; DT_NULL
    jz .do_rela
    cmp rax, DT_RELA
    jne .chk_relasz
    mov r8, [rsi + 8]
    jmp .next_dyn
.chk_relasz:
    cmp rax, DT_RELASZ
    jne .next_dyn
    mov r9, [rsi + 8]
.next_dyn:
    add rsi, 16
    jmp .dyn_lp

.do_rela:
    test r8, r8                         ; DT_RELA present? (sets ZF)
    jz .jump_entry
    test r9, r9                         ; DT_RELASZ > 0?
    jz .jump_entry
    add r8, rbp                         ; rela_ptr = load_base + DT_RELA
.rela_lp:
    cmp r9, 24                          ; each Elf64_Rela entry is 24 bytes
    jl .jump_entry
    mov eax, [r8 + 8]                   ; low 32 bits of r_info = ELF64_R_TYPE(r_info)
    cmp eax, R_X86_64_REL               ; type == 8 (R_X86_64_RELATIVE)?
    jne .next_rela
    mov rdi, [r8 + 0]                   ; r_offset (virtual offset from load_base)
    mov rax, [r8 + 16]                  ; r_addend
    add rax, rbp                        ; relocated value = load_base + r_addend
    mov [rbp + rdi], rax                ; patch GOT/data slot: *(base + r_offset) = base + r_addend
.next_rela:
    add r8, 24                          ; advance to next Elf64_Rela
    sub r9, 24                          ; remaining bytes -= 24
    jmp .rela_lp

.jump_entry:
    vzeroupper                          ; clear upper YMM lanes before transferring to guest
    WRITE_FD STDOUT, msg_load, len_load

    ; Build clean initial Linux stack: [argc=1 | argv[0] | NULL | envp=NULL | AT_NULL(0,0)]
    and rsp, ~15                        ; enforce 16-byte stack alignment per SysV ABI
    sub rsp, 48                         ; allocate 6 qwords on stack
    mov qword [rsp + 0],  1             ; argc = 1
    mov qword [rsp + 8],  r13           ; argv[0] = guest path
    mov qword [rsp + 16], 0             ; argv[1] = NULL
    mov qword [rsp + 24], 0             ; envp[0] = NULL
    mov qword [rsp + 32], 0             ; AT_NULL
    mov qword [rsp + 40], 0

    lea rax, [rbp + r12]                ; rax = load_base + e_entry
    jmp rax                             ; transfer RIP directly to guest _start

.fail:
    EXIT_CODE 1
