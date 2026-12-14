NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

TARGET_UNOPT := aes_fma_unopt
TARGET_OPT   := aes_fma_opt
TARGET_C     := aes_fma_ref

.PHONY: all test clean
all: $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET_UNOPT): aes_fma_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o aes_fma_unopt.o
	$(LD) aes_fma_unopt.o -o $@

$(TARGET_OPT): aes_fma_opt.asm
	$(NASM) $(NASMFLAGS) $< -o aes_fma_opt.o
	$(LD) aes_fma_opt.o -o $@

$(TARGET_C): aes_fma_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./$(TARGET_UNOPT)
	@./$(TARGET_OPT)
	@./$(TARGET_C)
	@echo "[+] Module 42 (AES-NI + AVX2 FMA) test passed!"

clean:
	rm -f *.o $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
