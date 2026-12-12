# Standalone Makefile for CHIP-8 Virtual Machine (unopt + AVX2 opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := chip8
TARGET_UNOPT := chip8_unopt
TARGET_OPT   := chip8_opt
TARGET_C     := chip8_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): chip8.asm
	$(NASM) $(NASMFLAGS) $< -o chip8.o
	$(LD) $(LDFLAGS) chip8.o -o $@

$(TARGET_UNOPT): chip8_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o chip8_unopt.o
	$(LD) $(LDFLAGS) chip8_unopt.o -o $@

$(TARGET_OPT): chip8_opt.asm
	$(NASM) $(NASMFLAGS) $< -o chip8_opt.o
	$(LD) $(LDFLAGS) chip8_opt.o -o $@

$(TARGET_C): chip8_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		OUT=$$(./$$bin); \
		echo "$$OUT" | grep -q "CHIP-8 CPU execution cycle & framebuffer render verified successfully!" || (echo "[-] $$bin failed"; exit 1); \
	done
	@echo "[+] All 3 CHIP-8 VM implementations (unopt, AVX2 opt, C ref) PASSED!"

bench: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 50 runs = %5d ms\n" "$$bin" "$$ms"; \
	done

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)
