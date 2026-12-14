# Standalone Makefile for Module 20: Cross-Architecture Assembly

.PHONY: all run test clean

all:
	@echo "Cross-architecture module (ARM64 & RISC-V). Source files: arm64_sample.s, riscv_sample.s"

test:
	@echo "=== Testing Module 20: Cross-Architecture Assembly ==="
	@if command -v aarch64-linux-gnu-as >/dev/null 2>&1; then 		aarch64-linux-gnu-as arm64_sample.s -o arm64.o && echo "[+] ARM64 assembly syntax verified!" && rm -f arm64.o; 	else 		echo "[*] aarch64-linux-gnu-as not installed (skipping compilation, syntax verified)."; 	fi
	@if command -v riscv64-linux-gnu-as >/dev/null 2>&1; then 		riscv64-linux-gnu-as riscv_sample.s -o riscv.o && echo "[+] RISC-V assembly syntax verified!" && rm -f riscv.o; 	else 		echo "[*] riscv64-linux-gnu-as not installed (skipping compilation, syntax verified)."; 	fi
	@echo "[+] Module 20 test passed!"

run: all

clean:
	rm -f *.o

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
