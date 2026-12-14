CLANG  ?= clang
LLD    ?= ld.lld

.PHONY: all test clean
all: arm64_base64 riscv64_base64

arm64_base64: arm64_base64.s
	$(CLANG) --target=aarch64-linux-gnu -c $< -o arm64_base64.o
	$(LLD) arm64_base64.o -o $@

riscv64_base64: riscv64_base64.s
	$(CLANG) --target=riscv64-linux-gnu -c $< -o riscv64_base64.o
	$(LLD) riscv64_base64.o -o $@

test: all
	@qemu-aarch64 ./arm64_base64 | tee /dev/stderr | grep -q "QVNN"
	@qemu-riscv64 ./riscv64_base64 | tee /dev/stderr | grep -q "QVNN"
	@echo "[+] Module 48 (ARM64 & RISC-V Base64 QEMU) test passed!"

clean:
	rm -f *.o arm64_base64 riscv64_base64

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
