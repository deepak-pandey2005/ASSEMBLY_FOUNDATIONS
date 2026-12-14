# Standalone Makefile for Module 07: String & Arrays
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGETS := strlen_reverse array_sum strlen_opt
SRCS := strlen_reverse.asm array_sum.asm strlen_opt.asm
OBJS := $(SRCS:.asm=.o)

.PHONY: all run test clean

all: $(TARGETS)

%.o: %.asm
	$(NASM) $(NASMFLAGS) $< -o $@

strlen_reverse: strlen_reverse.o
	$(LD) $(LDFLAGS) $< -o $@

array_sum: array_sum.o
	$(LD) $(LDFLAGS) $< -o $@

strlen_opt: strlen_opt.o
	$(LD) $(LDFLAGS) $< -o $@

run: strlen_reverse
	./strlen_reverse

test: all
	@echo "=== Testing Module 07: String & Arrays ==="
	@./strlen_reverse >/dev/null && echo "[+] strlen_reverse executed successfully!"
	@./array_sum >/dev/null && echo "[+] array_sum executed successfully!"
	@./strlen_opt
	@echo "[+] Module 07 test passed!"

clean:
	rm -f $(OBJS) $(TARGETS)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
