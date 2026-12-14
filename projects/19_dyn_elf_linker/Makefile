NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: libguest.so dyn_link_opt dyn_link_ref

libguest.so: libguest.asm
	$(NASM) $(NASMFLAGS) $< -o libguest.o
	$(LD) -shared -z noexecstack libguest.o -o $@

dyn_link_opt: dyn_link_opt.asm
	$(NASM) $(NASMFLAGS) $< -o dyn_link_opt.o
	$(LD) dyn_link_opt.o -o $@

dyn_link_ref: dyn_link_ref.c
	$(CC) $(CFLAGS) $< -ldl -o $@

test: all
	@./dyn_link_opt
	@./dyn_link_ref
	@echo "[+] Project 19 (Dynamic ELF64 .so Symbol Linker) test passed!"

clean:
	rm -f *.o libguest.so dyn_link_opt dyn_link_ref
