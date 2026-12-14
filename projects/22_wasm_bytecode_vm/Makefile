NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra -march=native
LD        ?= ld

.PHONY: all test bench clean
all: wasm_vm_opt wasm_vm_ref

wasm_vm_opt: wasm_vm_opt.asm
	$(NASM) $(NASMFLAGS) $< -o wasm_vm_opt.o
	$(LD) wasm_vm_opt.o -o $@

wasm_vm_ref: wasm_vm_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./wasm_vm_opt
	@./wasm_vm_ref
	@echo "[+] Project 22 (WebAssembly Bytecode Stack VM) test passed!"

bench: all
	@../../scripts/rdtsc_bench.sh ./wasm_vm_opt ./wasm_vm_ref 25

clean:
	rm -f *.o wasm_vm_opt wasm_vm_ref
