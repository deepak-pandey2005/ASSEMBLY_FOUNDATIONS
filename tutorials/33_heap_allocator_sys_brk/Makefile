NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGET := heap_allocator
TARGET_OPT := heap_allocator_opt

.PHONY: all run test clean

all: $(TARGET) $(TARGET_OPT)

$(TARGET): heap_allocator.asm
	$(NASM) $(NASMFLAGS) $< -o heap_allocator.o
	$(LD) $(LDFLAGS) heap_allocator.o -o $@

$(TARGET_OPT): heap_allocator_opt.asm
	$(NASM) $(NASMFLAGS) $< -o heap_allocator_opt.o
	$(LD) $(LDFLAGS) heap_allocator_opt.o -o $@

run: $(TARGET)
	./$(TARGET)

test: all
	@./$(TARGET) >/dev/null
	@./$(TARGET_OPT)
	@rm -f canvas.ppm sound.wav
	@echo "[+] tutorials/33_heap_allocator_sys_brk (base + opt) test passed!"

clean:
	rm -f *.o $(TARGET) $(TARGET_OPT) canvas.ppm sound.wav

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
