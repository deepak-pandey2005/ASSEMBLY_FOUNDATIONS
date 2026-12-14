# Standalone Makefile for Module 04: Control Flow
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGETS := branches loop_sum
SRCS := branches.asm loop_sum.asm
OBJS := $(SRCS:.asm=.o)

.PHONY: all run test clean

all: $(TARGETS)

%.o: %.asm
	$(NASM) $(NASMFLAGS) $< -o $@

branches: branches.o
	$(LD) $(LDFLAGS) $< -o $@

loop_sum: loop_sum.o
	$(LD) $(LDFLAGS) $< -o $@

run: branches
	./branches

test: all
	@echo "=== Testing Module 04: Control Flow ==="
	@./branches >/dev/null && echo "[+] branches executed successfully!"
	@./loop_sum >/dev/null && echo "[+] loop_sum executed successfully!"
	@echo "[+] Module 04 test passed!"

clean:
	rm -f $(OBJS) $(TARGETS)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
