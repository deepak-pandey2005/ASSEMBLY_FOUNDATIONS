# Standalone Makefile for 16-bit Stereo WAV Synthesizer (unopt + opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := synth
TARGET_UNOPT := synth_unopt
TARGET_OPT   := synth_opt
TARGET_C     := synth_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): synth.asm
	$(NASM) $(NASMFLAGS) $< -o synth.o
	$(LD) $(LDFLAGS) synth.o -o $@

$(TARGET_UNOPT): synth_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o synth_unopt.o
	$(LD) $(LDFLAGS) synth_unopt.o -o $@

$(TARGET_OPT): synth_opt.asm
	$(NASM) $(NASMFLAGS) $< -o synth_opt.o
	$(LD) $(LDFLAGS) synth_opt.o -o $@

$(TARGET_C): synth_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		rm -f output.wav; \
		./$$bin >/dev/null; \
		SIZE=$$(stat -c%s output.wav); \
		if [ "$$SIZE" -ne 352844 ]; then echo "[-] $$bin bad size: $$SIZE"; exit 1; fi; \
		head -c 4 output.wav | grep -q "RIFF" || (echo "[-] $$bin invalid RIFF"; exit 1); \
	done
	@echo "[+] All 3 WAV Synthesizer implementations (unopt, opt, C ref) verified (352,844 bytes)!"

bench: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 20); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 20 runs = %5d ms\n" "$$bin" "$$ms"; \
	done

run: test

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) output.wav
