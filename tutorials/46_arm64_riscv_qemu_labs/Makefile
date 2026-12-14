CLANG  ?= clang
LLD    ?= ld.lld
CC     ?= gcc
CFLAGS ?= -O3 -Wall -Wextra

.PHONY: all test clean
all: arm64_lab riscv64_lab cross_ref

arm64_lab: arm64_lab.s
	$(CLANG) --target=aarch64-linux-gnu -c $< -o arm64_lab.o
	$(LLD) arm64_lab.o -o $@

riscv64_lab: riscv64_lab.s
	$(CLANG) --target=riscv64-linux-gnu -c $< -o riscv64_lab.o
	$(LLD) riscv64_lab.o -o $@

cross_ref: cross_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@qemu-aarch64 ./arm64_lab
	@qemu-riscv64 ./riscv64_lab
	@./cross_ref
	@echo "[+] Module 46 (ARM64 & RISC-V QEMU Cross-Arch Labs) test passed!"

clean:
	rm -f *.o arm64_lab riscv64_lab cross_ref

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
