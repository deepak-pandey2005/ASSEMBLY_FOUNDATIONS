# Standalone Makefile for Module 17: C & Python Interop
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?= -z noexecstack

CC ?= gcc
CFLAGS ?= -Wall -O2

all: test_c libasm_math.so

asm_math.o: asm_math.asm
	$(NASM) $(NASMFLAGS) $< -o $@

libasm_math.so: asm_math.o
	$(LD) $(LDFLAGS) -shared $< -o $@

test_c: test_c.c asm_math.o
	$(CC) $(CFLAGS) test_c.c asm_math.o -o $@

.PHONY: all run test clean

run: test_c
	./test_c

test: all
	@echo "=== Testing Module 17: C & Python Interop ==="
	@./test_c >/dev/null && echo "[+] C FFI interop test passed!"
	@python3 test_py.py >/dev/null && echo "[+] Python ctypes FFI interop test passed!"
	@echo "[+] Module 17 test passed!"

clean:
	rm -f asm_math.o libasm_math.so test_c

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
