NASM   ?= nasm
CC     ?= gcc
CFLAGS ?= -O3 -Wall -Wextra

.PHONY: all test clean
all: long_mode_boot.bin kernel64.img long_mode_ref

long_mode_boot.bin: long_mode_boot.asm
	$(NASM) -f bin $< -o $@

kernel64.img: kernel64.asm
	$(NASM) -f bin -w-implicit-abs-deprecated $< -o $@

long_mode_ref: long_mode_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@SIZE=$$(stat -c%s long_mode_boot.bin); \
	[ "$$SIZE" -eq 512 ] || (echo "[-] Boot sector must be 512 bytes, got $$SIZE"; exit 1)
	@./long_mode_ref
	@rm -f serial.out
	@timeout 5 qemu-system-x86_64 -nodefaults -M pc -drive format=raw,file=kernel64.img -device isa-debug-exit,iobase=0xf4,iosize=0x04 -serial file:serial.out -display none -no-reboot || true
	@cat serial.out
	@grep -q "64-BIT LONG MODE KERNEL ONLINE" serial.out || { echo "[-] QEMU kernel64 boot failed!"; rm -f serial.out; exit 1; }
	@grep -q "INT 0x80 HANDLED" serial.out || { echo "[-] QEMU IDT INT 0x80 failed!"; rm -f serial.out; exit 1; }
	@rm -f serial.out
	@echo "[+] Module 44 (Bare-Metal 64-bit Long Mode Micro-Kernel + IDT + UART in QEMU) test passed!"

clean:
	rm -f long_mode_boot.bin kernel64.img long_mode_ref serial.out

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
