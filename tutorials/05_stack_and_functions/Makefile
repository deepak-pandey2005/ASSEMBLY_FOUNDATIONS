# Standalone Makefile for Module 05: Stack & Functions
NASM ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD ?= ld
LDFLAGS ?=

TARGETS := function_call stack_frame
SRCS := function_call.asm stack_frame.asm
OBJS := $(SRCS:.asm=.o)

.PHONY: all run test clean

all: $(TARGETS)

%.o: %.asm
	$(NASM) $(NASMFLAGS) $< -o $@

function_call: function_call.o
	$(LD) $(LDFLAGS) $< -o $@

stack_frame: stack_frame.o
	$(LD) $(LDFLAGS) $< -o $@

run: function_call
	./function_call

test: all
	@echo "=== Testing Module 05: Stack & Functions ==="
	@./function_call >/dev/null && echo "[+] function_call executed successfully!"
	@./stack_frame >/dev/null && echo "[+] stack_frame executed successfully!"
	@echo "[+] Module 05 test passed!"

clean:
	rm -f $(OBJS) $(TARGETS)

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
