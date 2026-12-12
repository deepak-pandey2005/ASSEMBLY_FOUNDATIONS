# Standalone Makefile for 3D Sphere Raytracer (unopt + AVX2 opt + C ref)

NASM      := nasm
NASMFLAGS := -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        := gcc
CFLAGS    := -O3 -Wall -Wextra -march=native
LD        := ld
LDFLAGS   :=

TARGET       := raytrace
TARGET_UNOPT := raytrace_unopt
TARGET_OPT   := raytrace_opt
TARGET_C     := raytrace_ref

.PHONY: all run test bench clean

all: $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C)

$(TARGET): raytrace.asm
	$(NASM) $(NASMFLAGS) $< -o raytrace.o
	$(LD) $(LDFLAGS) raytrace.o -o $@

$(TARGET_UNOPT): raytrace_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o raytrace_unopt.o
	$(LD) $(LDFLAGS) raytrace_unopt.o -o $@

$(TARGET_OPT): raytrace_opt.asm
	$(NASM) $(NASMFLAGS) $< -o raytrace_opt.o
	$(LD) $(LDFLAGS) raytrace_opt.o -o $@

$(TARGET_C): raytrace_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@echo "Rendering 3D sphere raytraced image (unopt, AVX2 opt, C ref)..."
	@rm -f render.ppm render_unopt.ppm render_opt.ppm render_c.ppm
	@./$(TARGET_UNOPT) && mv render.ppm render_unopt.ppm
	@./$(TARGET_OPT)   && mv render.ppm render_opt.ppm
	@./$(TARGET_C)     && cp render.ppm render_c.ppm
	@cmp -s render_unopt.ppm render_opt.ppm || (echo "[-] AVX2 opt output mismatch!" && exit 1)
	@cmp -s render_unopt.ppm render_c.ppm   || (echo "[-] C ref output mismatch!" && exit 1)
	@SIZE=$$(stat -c%s render.ppm); \
	if [ "$$SIZE" -eq 307215 ]; then \
		echo "[+] File size verified: $$SIZE bytes (15-byte P6 header + 320x320x3 RGB pixels)"; \
	else \
		echo "[-] Unexpected file size: $$SIZE bytes"; exit 1; \
	fi
	@echo "[+] Bit-exact match across raytrace_unopt, raytrace_opt (AVX2), and raytrace_ref (C)!"
	@rm -f render_unopt.ppm render_opt.ppm render_c.ppm

bench: all
	@for bin in $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C); do \
		t0=$$(date +%s%N); \
		for i in $$(seq 1 20); do ./$$bin >/dev/null; done; \
		t1=$$(date +%s%N); \
		ms=$$(( (t1 - t0) / 1000000 )); \
		printf "  %-18s 20 runs = %5d ms\n" "$$bin" "$$ms"; \
	done

run: test
	@echo "[*] render.ppm is ready."

clean:
	rm -f *.o $(TARGET) $(TARGET_UNOPT) $(TARGET_OPT) $(TARGET_C) render.ppm render_unopt.ppm render_opt.ppm render_c.ppm
