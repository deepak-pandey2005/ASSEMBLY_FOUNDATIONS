# Standalone Makefile for Module 27: Minimal ELF Golfing
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGET := tiny_golf
SRC := tiny_golf.asm

.PHONY: all run test clean

all: $(TARGET)

$(TARGET): $(SRC)
	$(NASM) -f bin $< -o $@
	@chmod +x $@

run: $(TARGET)
	./$(TARGET) || true

test: $(TARGET)
	@echo "=== Testing Module 27: Minimal ELF Golfing ==="
	@./$(TARGET); ret=$$?; [ $$ret -eq 42 ] && echo "[+] Exit code 42 verified ($$(stat -c%s $(TARGET)) bytes)!" || exit 1
	@echo "[+] Module 27 test passed!"

clean:
	rm -f $(TARGET)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
