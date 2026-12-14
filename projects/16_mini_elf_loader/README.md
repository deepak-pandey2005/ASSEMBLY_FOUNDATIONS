# Project 16: Custom Mini ELF64 Loader (`sys_mmap` `PT_LOAD` Mapper)

Parses an `Elf64_Ehdr` + `Elf64_Phdr` table, validates `\x7FELF`, maps `PT_LOAD` segments into an `RWX` `mmap` region, and invokes `e_entry` directly in-process.

## Byte-by-Byte `Elf64_Ehdr` (64B) & `Elf64_Phdr` (56B)
```text
Elf64_Ehdr: [0..3] 7F 45 4C 46 | [16..17] e_type | [24..31] e_entry | [32..39] e_phoff | [56..57] e_phnum
Elf64_Phdr: [0..3] p_type (1)  | [8..15] p_offset| [16..23] p_vaddr | [32..39] p_filesz| [40..47] p_memsz
```
