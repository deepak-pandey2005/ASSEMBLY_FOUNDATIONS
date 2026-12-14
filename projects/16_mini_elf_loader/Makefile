NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: mini_ld_unopt mini_ld_opt mini_ld_ref mini_ld_dyn guest_pie

mini_ld_unopt: mini_ld_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o mini_ld_unopt.o
	$(LD) mini_ld_unopt.o -o $@

mini_ld_opt: mini_ld_opt.asm
	$(NASM) $(NASMFLAGS) $< -o mini_ld_opt.o
	$(LD) mini_ld_opt.o -o $@

mini_ld_ref: mini_ld_ref.c
	$(CC) $(CFLAGS) $< -o $@

mini_ld_dyn: mini_ld_dyn.asm
	$(NASM) $(NASMFLAGS) $< -o mini_ld_dyn.o
	$(LD) mini_ld_dyn.o -o $@

guest_pie: guest_pie.asm
	$(NASM) $(NASMFLAGS) $< -o guest_pie.o
	$(LD) -pie --no-dynamic-linker guest_pie.o -o $@

test: all
	@./mini_ld_unopt
	@./mini_ld_opt
	@./mini_ld_ref
	@./mini_ld_dyn ./guest_pie
	@echo "[+] All 4 Mini ELF64 Loader implementations (unopt, AVX2 opt, C ref, external PIE dyn) PASSED!"

bench: all
	@for bin in mini_ld_unopt mini_ld_opt mini_ld_ref; do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		printf "  %-18s 50 runs = %5d ms\n" "$$bin" "$$(( (t1 - t0) / 1000000 ))"; \
	done

clean:
	rm -f *.o mini_ld_unopt mini_ld_opt mini_ld_ref mini_ld_dyn guest_pie
