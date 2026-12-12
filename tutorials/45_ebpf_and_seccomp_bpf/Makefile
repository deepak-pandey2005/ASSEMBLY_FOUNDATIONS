NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
CC        ?= gcc
CFLAGS    ?= -O3 -Wall -Wextra
LD        ?= ld

.PHONY: all test clean
all: bpf_encode_unopt bpf_encode_opt bpf_encode_ref

bpf_encode_unopt: bpf_encode_unopt.asm
	$(NASM) $(NASMFLAGS) $< -o bpf_encode_unopt.o
	$(LD) bpf_encode_unopt.o -o $@

bpf_encode_opt: bpf_encode_opt.asm
	$(NASM) $(NASMFLAGS) $< -o bpf_encode_opt.o
	$(LD) bpf_encode_opt.o -o $@

bpf_encode_ref: bpf_encode_ref.c
	$(CC) $(CFLAGS) $< -o $@

test: all
	@./bpf_encode_unopt
	@./bpf_encode_opt
	@./bpf_encode_ref
	@echo "[+] Module 45 (eBPF & Seccomp-BPF Bytecode) test passed!"

clean:
	rm -f *.o bpf_encode_unopt bpf_encode_opt bpf_encode_ref
