# Standalone Makefile for Memory-Mapped KV Store CLI (unopt + AVX2 opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := mkvstore
TARGET_UNOPT := mkvstore_unopt
TARGET_OPT   := mkvstore_opt
TARGET_C     := mkvstore_ref

.PHONY: all run test clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): mkvstore.asm
	$(NASM) $(NASMFLAGS) $< -o mkvstore.o
	$(LD) $(LDFLAGS) mkvstore.o -o $@

$(TARGET_UNOPT): mkvstore_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o mkvstore_unopt.o
	$(LD) $(LDFLAGS) mkvstore_unopt.o -o $@

$(TARGET_OPT): mkvstore_opt.asm
	$(NASM) $(NASMFLAGS) $< -o mkvstore_opt.o
	$(LD) $(LDFLAGS) mkvstore_opt.o -o $@

$(TARGET_C): mkvstore_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		rm -f data.mkv; \
		./$$bin set user root >/dev/null; \
		./$$bin set port 8080 >/dev/null; \
		VAL=$$(./$$bin get user); \
		if [ "$$VAL" != "root" ]; then echo "[-] $$bin get user failed: $$VAL"; exit 1; fi; \
		./$$bin set port 9090 >/dev/null; \
		VAL2=$$(./$$bin get port); \
		if [ "$$VAL2" != "9090" ]; then echo "[-] $$bin overwrite failed: $$VAL2"; exit 1; fi; \
		./$$bin dump >/dev/null; \
	done
	@echo "[+] All 3 mkvstore implementations (unopt, AVX2 opt, C ref) PASSED!"

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) data.mkv
