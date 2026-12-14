NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

TARGET_UNOPT := avx512_demo_unopt
TARGET_OPT   := avx512_demo_opt
TARGET_C     := avx512_demo_ref

.PHONY: all test clean
all: $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET_UNOPT): avx512_demo_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o avx512_demo_unopt.o
	$(LD) avx512_demo_unopt.o -o $@

$(TARGET_OPT): avx512_demo_opt.asm
	$(NASM) $(NASMFLAGS) $< -o avx512_demo_opt.o
	$(LD) avx512_demo_opt.o -o $@

$(TARGET_C): avx512_demo_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./$(TARGET_UNOPT)
	@./$(TARGET_OPT)
	@./$(TARGET_C)
	@echo "[+] Module 43 (AVX-512 ZMM & Opmask with CPUID dispatch) test passed!"

clean:
	rm -f *.o $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
