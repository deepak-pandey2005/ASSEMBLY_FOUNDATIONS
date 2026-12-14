NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: lz77_opt lz77_ref

lz77_opt: lz77_opt.asm
	$(NASM) $(NASMFLAGS) $< -o lz77_opt.o
	$(LD) lz77_opt.o -o $@

lz77_ref: lz77_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./lz77_opt
	@./lz77_ref
	@echo "[+] Project 24 (LZ77 Sliding-Window Compressor) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./lz77_opt ./lz77_ref 25

clean:
	rm -f *.o lz77_opt lz77_ref
