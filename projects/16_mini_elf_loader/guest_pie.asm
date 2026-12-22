; ==============================================================================
; projects/16_mini_elf_loader/guest_pie.asm
; Standalone Position-Independent ELF64 Guest Binary (ET_DYN / PIE)
; Loaded from disk and executed by mini_ld_dyn!
; ==============================================================================
;
; CPU EXECUTION & PIE RIP-RELATIVE ADDRESSING DIAGRAM:
; +--------------------------------------------------------------------------+
; | mini_ld_dyn maps this ET_DYN ELF into an arbitrary load_base (rbp)       |
; | and jumps to (load_base + e_entry):                                      |
; |                                                                          |
; |   _start:                                                                |
; |     1) `default rel` -> `WRITE_FD` uses `lea rsi, [rel msg_guest]`       |
; |        which encodes RIP-relative offset (position-independent!)         |
; |     2) SYS_WRITE(1, msg_guest, len_guest) -> Ring-3 -> Ring-0 -> stdout  |
; |     3) SYS_EXIT(0) -> terminates process cleanly                         |
; +--------------------------------------------------------------------------+
default rel
%include "../../lib/io.inc"

section .data
    msg_guest: db "[+] [GUEST PIE] Executed from external ELF64 via mini_ld_dyn!", 10
    len_guest: equ $ - msg_guest

section .text
global _start
_start:
    WRITE_FD STDOUT, msg_guest, len_guest
    EXIT_CODE 0
