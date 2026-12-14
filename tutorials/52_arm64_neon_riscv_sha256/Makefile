CLANG ?= clang
LLD   ?= ld.lld

.PHONY: all test clean
all: arm64_neon_add riscv64_sha256

arm64_neon_add: arm64_neon_add.s
	$(CLANG) --target=aarch64-linux-gnu -c $< -o arm64_neon_add.o
	$(LLD) arm64_neon_add.o -o $@

riscv64_sha256: riscv64_sha256.s
	$(CLANG) --target=riscv64-linux-gnu -c $< -o riscv64_sha256.o
	$(LLD) riscv64_sha256.o -o $@

test: all
	@qemu-aarch64 ./arm64_neon_add
	@qemu-riscv64 ./riscv64_sha256
	@echo "[+] Module 52 (ARM64 NEON + RISC-V SHA-256 in QEMU) test passed!"

clean:
	rm -f *.o arm64_neon_add riscv64_sha256
