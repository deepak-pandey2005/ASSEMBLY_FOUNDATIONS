# Standalone Makefile for Pure Assembly Brainfuck JIT (unopt + opt JIT + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := asm_bfjit
TARGET_UNOPT := asm_bfjit_unopt
TARGET_OPT   := asm_bfjit_opt
TARGET_C     := asm_bfjit_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): bf_jit.asm
	$(NASM) $(NASMFLAGS) $< -o bf_jit.o
	$(LD) $(LDFLAGS) bf_jit.o -o $@

$(TARGET_UNOPT): bf_jit_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o bf_jit_unopt.o
	$(LD) $(LDFLAGS) bf_jit_unopt.o -o $@

$(TARGET_OPT): bf_jit_opt.asm
	$(NASM) $(NASMFLAGS) $< -o bf_jit_opt.o
	$(LD) $(LDFLAGS) bf_jit_opt.o -o $@

$(TARGET_C): bf_jit_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		OUT=$$(./$$bin); \
		echo "$$OUT" | grep -q "Hello World!" || (echo "[-] $$bin default failed"; exit 1); \
		OUT2=$$(./$$bin -e "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++."); \
		echo "$$OUT2" | grep -q "A" || (echo "[-] $$bin inline -e failed"; exit 1); \
	done
	@echo "[+] All 3 Brainfuck engines (unopt interp, opt JIT, C ref) PASSED!"

bench: all
	@printf "++++++++++[>++++++++++[>++++++++++<-]<-]+++." > /tmp/bf_bench.bf
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 20); do ./$$bin /tmp/bf_bench.bf >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 20 runs = %5d ms\n" "$$bin" "$$ms"; \
	done
	@rm -f /tmp/bf_bench.bf

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) test_program.bf
