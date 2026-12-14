# Standalone Makefile for Module: 26_terminal_graphics_and_raw_io
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGET := ansi_canvas
TARGET_OPT := ansi_canvas_opt
SRC := ansi_canvas.asm
OBJ := ansi_canvas.o

.PHONY: all run test clean

all: $(TARGET) $(TARGET_OPT)

$(OBJ): $(SRC)
	$(NASM) $(NASMFLAGS) $< -o $@

$(TARGET): $(OBJ)
	$(LD) $(LDFLAGS) $< -o $@

ansi_canvas_opt.o: ansi_canvas_opt.asm
	$(NASM) $(NASMFLAGS) $< -o $@

$(TARGET_OPT): ansi_canvas_opt.o
	$(LD) $(LDFLAGS) $< -o $@

run: $(TARGET)
	./$(TARGET)

test: all
	@echo "=== Testing Module: 26_terminal_graphics_and_raw_io ==="
	@./ansi_canvas >/dev/null && echo '[+] ansi_canvas executed successfully!'
	@./ansi_canvas_opt >/dev/null && echo '[+] ansi_canvas_opt executed successfully!'
	@echo "[+] Module 26_terminal_graphics_and_raw_io test passed!"

clean:
	rm -f $(OBJ) ansi_canvas_opt.o $(TARGET) $(TARGET_OPT)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
