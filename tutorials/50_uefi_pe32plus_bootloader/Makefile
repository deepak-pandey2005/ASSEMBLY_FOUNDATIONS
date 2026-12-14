NASM ?= nasm

.PHONY: all test clean
all: BOOTX64.EFI

BOOTX64.EFI: bootx64.asm
	$(NASM) -f bin $< -o $@

test: all
	@file BOOTX64.EFI | tee /dev/stderr | grep -q "PE32+ executable for EFI"
	@echo "[+] Module 50 (Handcrafted UEFI PE32+ BOOTX64.EFI) verified!"

clean:
	rm -f BOOTX64.EFI
