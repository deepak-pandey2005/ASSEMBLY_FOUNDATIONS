NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: fiber_rt_opt fiber_rt_ref

fiber_rt_opt: fiber_rt_opt.asm
	$(NASM) $(NASMFLAGS) $< -o fiber_rt_opt.o
	$(LD) fiber_rt_opt.o -o $@

fiber_rt_ref: fiber_rt_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./fiber_rt_opt | grep -q "checksum=150000"
	@./fiber_rt_ref | grep -q "checksum=150000"
	@echo "[+] Project 27 (User-Space x86-64 Fiber Runtime) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./fiber_rt_opt ./fiber_rt_ref 10

clean:
	rm -f *.o fiber_rt_opt fiber_rt_ref
