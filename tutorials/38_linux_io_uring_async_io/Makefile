NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGET := io_uring_demo
TARGET_OPT := io_uring_demo_opt

.PHONY: all run test clean

all: $(TARGET) $(TARGET_OPT)

$(TARGET): io_uring_demo.asm
	$(NASM) $(NASMFLAGS) $< -o io_uring_demo.o
	$(LD) $(LDFLAGS) io_uring_demo.o -o $@

$(TARGET_OPT): io_uring_demo_opt.asm
	$(NASM) $(NASMFLAGS) $< -o io_uring_demo_opt.o
	$(LD) $(LDFLAGS) io_uring_demo_opt.o -o $@

run: $(TARGET)
	./$(TARGET)

test: all
	@./$(TARGET) >/dev/null
	@./$(TARGET_OPT)
	@rm -f canvas.ppm sound.wav
	@echo "[+] tutorials/38_linux_io_uring_async_io (base + opt) test passed!"

clean:
	rm -f *.o $(TARGET) $(TARGET_OPT) canvas.ppm sound.wav

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
