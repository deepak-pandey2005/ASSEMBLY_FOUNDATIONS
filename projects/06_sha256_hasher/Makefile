# Standalone Makefile for SHA-256 Hasher CLI (unopt + AVX2/BMI2 opt + SHA-NI + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := sha256
TARGET_UNOPT := sha256_unopt
TARGET_OPT   := sha256_opt
TARGET_SHANI := sha256_shani
TARGET_C     := sha256_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_SHANI) $(TARGET_C)

$(TARGET): sha256.asm
	$(NASM) $(NASMFLAGS) $< -o sha256.o
	$(LD) $(LDFLAGS) sha256.o -o $@

$(TARGET_UNOPT): sha256_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o sha256_unopt.o
	$(LD) $(LDFLAGS) sha256_unopt.o -o $@

$(TARGET_OPT): sha256_opt.asm
	$(NASM) $(NASMFLAGS) $< -o sha256_opt.o
	$(LD) $(LDFLAGS) sha256_opt.o -o $@

$(TARGET_SHANI): sha256_shani.asm
	$(NASM) $(NASMFLAGS) $< -o sha256_shani.o
	$(LD) $(LDFLAGS) sha256_shani.o -o $@

$(TARGET_C): sha256_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@echo "Testing SHA-256 (unopt, AVX2+BMI2 opt, SHA-NI via QEMU, C ref)..."
	@V1="ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"; \
	V2="248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"; \
	for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		H1=$$(printf "abc" | ./$$bin | grep "SHA-256:" | awk '{print $$3}'); \
		H2=$$(printf "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" | ./$$bin | grep "SHA-256:" | awk '{print $$3}'); \
		if [ "$$H1" != "$$V1" ] || [ "$$H2" != "$$V2" ]; then echo "[-] $$bin FAILED!"; exit 1; fi; \
	done
	@H1_SHANI=$$(printf "abc" | qemu-x86_64 -cpu max ./$(TARGET_SHANI) | grep "SHA-256:" | awk '{print $$3}'); \
	H2_SHANI=$$(printf "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" | qemu-x86_64 -cpu max ./$(TARGET_SHANI) | grep "SHA-256:" | awk '{print $$3}'); \
	V1="ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"; \
	V2="248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"; \
	if [ "$$H1_SHANI" != "$$V1" ] || [ "$$H2_SHANI" != "$$V2" ]; then echo "[-] sha256_shani FAILED! ($$H1_SHANI)"; exit 1; fi
	@echo "[+] All 4 SHA-256 implementations (unopt, AVX2+BMI2, SHA-NI/QEMU, C) passed NIST vectors!"

bench: all
	@dd if=/dev/urandom of=/tmp/sha_bench.bin bs=1024 count=4 status=none
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 50); do ./$$bin < /tmp/sha_bench.bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 50 x 4KB = %5d ms\n" "$$bin" "$$ms"; \
	done
	@rm -f /tmp/sha_bench.bin

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_SHANI) $(TARGET_C)
