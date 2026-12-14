NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: expr_jit_opt expr_jit_ref

expr_jit_opt: expr_jit_opt.asm
	$(NASM) $(NASMFLAGS) $< -o expr_jit_opt.o
	$(LD) expr_jit_opt.o -o $@

expr_jit_ref: expr_jit_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./expr_jit_opt
	@./expr_jit_ref
	@echo "[+] Project 20 (Expression Native x86-64 JIT) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./expr_jit_opt ./expr_jit_ref 25

clean:
	rm -f *.o expr_jit_opt expr_jit_ref
