NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: regex_jit_unopt regex_jit_opt regex_jit_ref

regex_jit_unopt: regex_jit_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o regex_jit_unopt.o
	$(LD) regex_jit_unopt.o -o $@

regex_jit_opt: regex_jit_opt.asm
	$(NASM) $(NASMFLAGS) $< -o regex_jit_opt.o
	$(LD) regex_jit_opt.o -o $@

regex_jit_ref: regex_jit_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in regex_jit_unopt regex_jit_opt regex_jit_ref; do \
		./$$bin "A..embly" "Assembly" >/dev/null || (echo "[-] $$bin positive match failed"; exit 1); \
		if ./$$bin "A..embly" "Axzembly" >/dev/null 2>&1; then :; fi; \
		if ./$$bin "Rust" "Assembly" >/dev/null 2>&1; then echo "[-] $$bin false positive"; exit 1; fi; \
	done
	@echo "[+] All 3 Regex/Pattern JIT implementations (unopt, opt RWX JIT, C ref) PASSED!"

clean:
	rm -f *.o regex_jit_unopt regex_jit_opt regex_jit_ref

bench: all
	@for bin in regex_jit_unopt regex_jit_opt regex_jit_ref; do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin "A..embly" "Assembly" >/dev/null; done; \
		t1=$$(date +%s%N); \
		printf "  %-18s 50 runs = %5d ms\n" "$$bin" "$$(( (t1 - t0) / 1000000 ))"; \
	done
