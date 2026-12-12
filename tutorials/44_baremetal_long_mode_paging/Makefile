NASM   ?= nasm
CC     ?= gcc
CFLAGS ?= -O3 -Wall -Wextra

.PHONY: all test clean
all: long_mode_boot.bin long_mode_ref

long_mode_boot.bin: long_mode_boot.asm
	$(NASM) -f bin $< -o $@

long_mode_ref: long_mode_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@SIZE=$$(stat -c%s long_mode_boot.bin); \
	[ "$$SIZE" -eq 512 ] || (echo "[-] Boot sector must be 512 bytes, got $$SIZE"; exit 1); \
	./long_mode_ref
	@echo "[+] Module 44 (Bare-Metal 64-bit Long Mode & 4-Level Paging, 512B MBR) test passed!"

clean:
	rm -f long_mode_boot.bin long_mode_ref
