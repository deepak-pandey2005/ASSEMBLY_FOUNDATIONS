# Project 19: Dynamic ELF64 `.so` Linker (`DT_SYMTAB` + `DT_STRTAB` Resolver)

Maps a real `libguest.so` shared object via `sys_mmap`, parses `PT_DYNAMIC` (`DT_SYMTAB`, `DT_STRTAB`), resolves `"guest_magic_add"` by name, and invokes `guest_magic_add(20, 22) == 42`.
