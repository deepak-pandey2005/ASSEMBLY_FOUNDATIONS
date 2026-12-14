; Shared Library Guest (libguest.so) loaded by dyn_link_opt
default rel
section .text
global guest_magic_add:function
guest_magic_add:
    lea eax, [rdi + rsi]
    ret
