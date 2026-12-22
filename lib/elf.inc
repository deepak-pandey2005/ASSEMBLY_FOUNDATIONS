; ==============================================================================
; lib/elf.inc — Shared ELF64 Header, Program Header, Dynamic & Reloc Offsets
; ==============================================================================
;
; CPU / LOADER EXECUTION VISUAL: HOW LINUX & CUSTOM LOADERS MAP AN ELF64 BINARY
; ------------------------------------------------------------------------------
;   File on Disk / mmap()           Virtual Memory (Ring 3 Address Space)
;   ┌──────────────────────────┐    ┌────────────────────────────────────────┐
;   │ Elf64_Ehdr (64 bytes)    │───▶│ e_entry -> RIP jump target             │
;   │   magic = 0x7F 'E''L''F' │    │ e_phoff -> Program Header Table        │
;   ├──────────────────────────┤    ├────────────────────────────────────────┤
;   │ Elf64_Phdr[] (56B each)  │    │                                        │
;   │   PT_LOAD    (map R/X/W) │───▶│ sys_mmap(p_vaddr, p_memsz, PROT_...)   │
;   │   PT_INTERP  (ld-linux)  │───▶│ Kernel invokes dynamic linker if set   │
;   │   PT_DYNAMIC (.dynamic)  │───▶│ Walk DT_RELA / DT_JMPREL -> patch GOT  │
;   └──────────────────────────┘    └────────────────────────────────────────┘
; ==============================================================================
%ifndef LIB_ELF_INC
%define LIB_ELF_INC

; ELF64 Identification Constants (e_ident / e_machine)
%define ELF_MAGIC        0x464C457F ; Little-endian bytes: 7F 45 4C 46 ("\x7fELF")
%define ELFCLASS64       2          ; 64-bit ELF object class (e_ident[EI_CLASS])
%define EM_X86_64        62         ; AMD x86-64 machine architecture (e_machine)

; Program Header Types (Elf64_Phdr.p_type)
%define PT_LOAD          1          ; Loadable segment mapped into virtual memory
%define PT_DYNAMIC       2          ; Dynamic linking metadata (.dynamic section)
%define PT_INTERP        3          ; Path to dynamic linker (/lib64/ld-linux-x86-64.so.2)

; Dynamic Section Tags (Elf64_Dyn.d_tag)
%define DT_NULL          0          ; Marks end of _DYNAMIC array
%define DT_STRTAB        5          ; Address of dynamic string table (.dynstr)
%define DT_SYMTAB        6          ; Address of dynamic symbol table (.dynsym)
%define DT_RELA          7          ; Address of Rela relocation table (.rela.dyn)
%define DT_RELASZ        8          ; Total byte size of .rela.dyn
%define DT_JMPREL        23         ; Address of PLT relocations (.rela.plt)

; x86-64 Dynamic Relocation Types (ELF64_R_TYPE(r_info))
%define R_X86_64_GLOB_DAT  6        ; GOT entry = S (symbol address)
%define R_X86_64_JUMP_SLOT 7        ; PLT/GOT entry = S (lazy/eager function ptr)
%define R_X86_64_RELATIVE  8        ; PIE base fixup: *(base + r_offset) = base + r_addend

; Structure Byte Sizes (for pointer stride arithmetic in loader loops)
%define EHDR_SIZE        64         ; sizeof(Elf64_Ehdr)
%define PHDR_SIZE        56         ; sizeof(Elf64_Phdr)
%define SHDR_SIZE        64         ; sizeof(Elf64_Shdr)
%define SYM_SIZE         24         ; sizeof(Elf64_Sym)
%define RELA_SIZE        24         ; sizeof(Elf64_Rela)

%endif
