; ==============================================================================
; lib/elf.inc — Shared ELF64 Header, Program Header, Dynamic & Reloc Offsets
; ==============================================================================
%ifndef LIB_ELF_INC
%define LIB_ELF_INC

%define ELF_MAGIC        0x464C457F
%define ELFCLASS64       2
%define EM_X86_64        62

%define PT_LOAD          1
%define PT_DYNAMIC       2
%define PT_INTERP        3

%define DT_NULL          0
%define DT_STRTAB        5
%define DT_SYMTAB        6
%define DT_RELA          7
%define DT_RELASZ        8
%define DT_JMPREL        23

%define R_X86_64_GLOB_DAT  6
%define R_X86_64_JUMP_SLOT 7
%define R_X86_64_RELATIVE  8

%define EHDR_SIZE        64
%define PHDR_SIZE        56
%define SHDR_SIZE        64
%define SYM_SIZE         24
%define RELA_SIZE        24

%endif
