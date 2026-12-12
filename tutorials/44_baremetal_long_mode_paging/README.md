# Module 44: Bare-Metal 64-Bit Long Mode, GDT & 4-Level Paging

Transitions an x86 CPU from 16-bit Real Mode directly to **64-bit Long Mode** in a 512-byte MBR boot sector (`0x7C00`, `0xAA55`), setting up `CR4.PAE`, `CR3` (PML4 -> PDPT -> PD 2 MiB huge page), `IA32_EFER.LME`, `CR0.PG`, and a 64-bit GDT.

## Byte-by-Byte 64-Bit Virtual Address & Page Table Entry (PTE)
```text
Virtual Address (48-bit canonical):
  [63..48 Sign] [47..39 PML4] [38..30 PDPT] [29..21 PD] [20..12 PT] [11..0 Offset]
                   9 bits        9 bits        9 bits       9 bits       12 bits

64-Bit Page Table Entry (8 bytes):
  Bit 0: P (Present) | Bit 1: R/W | Bit 2: U/S | Bit 7: PS (2MiB Huge) | Bit 63: NX
```
