NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: x86_codec_opt x86_codec_ref

x86_codec_opt: x86_codec_opt.asm
	$(NASM) $(NASMFLAGS) $< -o x86_codec_opt.o
	$(LD) x86_codec_opt.o -o $@

x86_codec_ref: x86_codec_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./x86_codec_opt
	@./x86_codec_ref
	@echo "[+] Project 21 (x86-64 Instruction Encoder & ModR/M Decoder) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./x86_codec_opt ./x86_codec_ref 25

clean:
	rm -f *.o x86_codec_opt x86_codec_ref
