# Standalone Makefile for POSIX tar Archiver & Extractor CLI (unopt + opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := asm_tar
TARGET_UNOPT := asm_tar_unopt
TARGET_OPT   := asm_tar_opt
TARGET_C     := asm_tar_ref

.PHONY: all run test clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): tar_archiver.asm
	$(NASM) $(NASMFLAGS) $< -o tar_archiver.o
	$(LD) $(LDFLAGS) tar_archiver.o -o $@

$(TARGET_UNOPT): tar_archiver_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o tar_archiver_unopt.o
	$(LD) $(LDFLAGS) tar_archiver_unopt.o -o $@

$(TARGET_OPT): tar_archiver_opt.asm
	$(NASM) $(NASMFLAGS) $< -o tar_archiver_opt.o
	$(LD) $(LDFLAGS) tar_archiver_opt.o -o $@

$(TARGET_C): tar_archiver_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@echo "Assembly Foundations Project 11: POSIX tar archiver!" > file_alpha.txt
	@echo "Testing multi-block payloads and padding verification." > file_beta.txt
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT); do \
		./$$bin create test_bundle.tar file_alpha.txt file_beta.txt >/dev/null; \
		./$$bin list test_bundle.tar >/dev/null; \
		tar -tf test_bundle.tar | grep -q "file_alpha.txt" || (echo "[-] $$bin tar -tf failed"; exit 1); \
		rm -f file_alpha.txt file_beta.txt; \
		./$$bin extract test_bundle.tar >/dev/null; \
		grep -q "Assembly Foundations" file_alpha.txt || (echo "[-] $$bin extract failed"; exit 1); \
	done
	@./$(TARGET_C) create test_bundle.tar file_alpha.txt file_beta.txt
	@tar -tf test_bundle.tar | grep -q "file_beta.txt" || (echo "[-] asm_tar_ref failed"; exit 1)
	@rm -f file_alpha.txt file_beta.txt test_bundle.tar
	@echo "[+] All 3 tar archiver implementations (unopt, opt, C ref) PASSED!"

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) test_bundle.tar file_alpha.txt file_beta.txt
