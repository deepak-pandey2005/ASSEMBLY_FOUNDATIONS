; ==============================================================================
; projects/16_mini_elf_loader/guest_pie.asm
; Standalone Position-Independent ELF64 Guest Binary (ET_DYN / PIE)
; Loaded from disk and executed by mini_ld_dyn!
; ==============================================================================
default rel
%include "../common/io_helpers.inc"

section .data
    msg_guest: db "[+] [GUEST PIE] Executed from external ELF64 via mini_ld_dyn!", 10
    len_guest: equ $ - msg_guest

section .text
global _start
_start:
    WRITE_FD STDOUT, msg_guest, len_guest
    EXIT_CODE 0
