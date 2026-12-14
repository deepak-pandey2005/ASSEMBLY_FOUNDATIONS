NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test clean
all: chacha20_unopt chacha20_opt chacha20_ref

chacha20_unopt: chacha20_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o chacha20_unopt.o
	$(LD) chacha20_unopt.o -o $@

chacha20_opt: chacha20_opt.asm
	$(NASM) $(NASMFLAGS) $< -o chacha20_opt.o
	$(LD) chacha20_opt.o -o $@

chacha20_ref: chacha20_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./chacha20_unopt
	@./chacha20_opt
	@./chacha20_ref
	@echo "[+] Module 47 (ChaCha20 RFC 8439) test passed!"

clean:
	rm -f *.o chacha20_unopt chacha20_opt chacha20_ref

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
