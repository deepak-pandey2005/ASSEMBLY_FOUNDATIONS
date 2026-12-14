NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD        ?= ld

.PHONY: all test clean
all: mini_strace_opt

mini_strace_opt: mini_strace_opt.asm
	$(NASM) $(NASMFLAGS) $< -o mini_strace_opt.o
	$(LD) mini_strace_opt.o -o $@

test: all
	@./mini_strace_opt
	@echo "[+] Module 51 (Mini-Strace ptrace syscall interceptor) test passed!"

clean:
	rm -f *.o mini_strace_opt
