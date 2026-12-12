# Standalone Makefile for Base64 File Converter (unopt + AVX2 opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := b64encode
TARGET_UNOPT := b64encode_unopt
TARGET_OPT   := b64encode_opt
TARGET_C     := b64encode_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): b64encode.asm
	$(NASM) $(NASMFLAGS) $< -o b64encode.o
	$(LD) $(LDFLAGS) b64encode.o -o $@

$(TARGET_UNOPT): b64encode_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o b64encode_unopt.o
	$(LD) $(LDFLAGS) b64encode_unopt.o -o $@

$(TARGET_OPT): b64encode_opt.asm
	$(NASM) $(NASMFLAGS) $< -o b64encode_opt.o
	$(LD) $(LDFLAGS) b64encode_opt.o -o $@

$(TARGET_C): b64encode_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@echo "Testing Base64 File Converter (unopt, AVX2 opt, C ref)..."
	@printf "Assembly Foundations Pure x86-64 Linux Machine Code" > input.bin
	@EXPECTED=$$(base64 -w 0 input.bin); \
	for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		./$$bin >/dev/null; \
		ENCODED=$$(cat output.b64); \
		if [ "$$ENCODED" != "$$EXPECTED" ]; then \
			echo "[-] $$bin FAILED on short payload!"; exit 1; \
		fi; \
	done
	@dd if=/dev/urandom of=input.bin bs=1024 count=64 status=none
	@EXPECTED=$$(base64 -w 0 input.bin); \
	for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		./$$bin >/dev/null; \
		ENCODED=$$(cat output.b64); \
		if [ "$$ENCODED" != "$$EXPECTED" ]; then \
			echo "[-] $$bin FAILED on 64KB random payload!"; exit 1; \
		fi; \
	done
	@echo "[+] Bit-exact Base64 match across b64encode_unopt, b64encode_opt (AVX2), and b64encode_ref (C)!"
	@rm -f input.bin output.b64

bench: all
	@dd if=/dev/urandom of=input.bin bs=1024 count=2048 status=none
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 10); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 10 x 2MB = %5d ms\n" "$$bin" "$$ms"; \
	done
	@rm -f input.bin output.b64

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) input.bin output.b64
