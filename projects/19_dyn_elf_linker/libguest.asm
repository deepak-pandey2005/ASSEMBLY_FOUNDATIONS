; ==============================================================================
; Shared Library Guest (libguest.so) loaded dynamically by dyn_link_opt
;
; CPU Execution & Register Dataflow (System V AMD64 ABI):
;   Caller (dyn_link_opt)                   libguest.so (guest_magic_add)
;   +--------------------------+            +-------------------------------+
;   | mov edi, 20  (arg0)      |            | AGU: [rdi + rsi] = 20 + 22    |
;   | mov esi, 22  (arg1)      | --call---> | lea eax, [rdi + rsi]          |
;   | call rax (load+st_value) |            |   -> eax = 42, rax[63:32] = 0 |
;   | [rsp] <- return_rip      | <---ret--- |   -> RFLAGS untouched!        |
;   +--------------------------+            | pop rip ([rsp]), rsp += 8     |
;                                           +-------------------------------+
; ==============================================================================
default rel                             ; Use RIP-relative addressing by default for PIC (.so)
section .text
global guest_magic_add:function         ; Export ELF symbol with STT_FUNC type into .dynsym
guest_magic_add:
    lea eax, [rdi + rsi]                ; Compute 32-bit sum via AGU (Address Generation Unit):
                                        ;   reads RDI (20) + RSI (22), writes EAX = 42,
                                        ;   implicitly zero-extends bits 63:32 of RAX to 0;
                                        ;   leaves RFLAGS completely unmodified (unlike ADD)
    ret                                 ; Pop 8-byte return RIP from [RSP] (RSP += 8) & jump back
