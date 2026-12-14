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

bench:
	@nasm -f elf64 -w-implicit-abs-deprecated variant_unopt.asm -o variant_unopt.o && ld variant_unopt.o -o variant_unopt
	@nasm -f elf64 -w-implicit-abs-deprecated variant_opt.asm -o variant_opt.o && ld variant_opt.o -o variant_opt
	@gcc -O3 -Wall -Wextra ref.c -o ref_c
	@../../scripts/rdtsc_bench.sh ./variant_unopt ./variant_opt ./ref_c 15
	@rm -f variant_unopt.o variant_opt.o variant_unopt variant_opt ref_c
