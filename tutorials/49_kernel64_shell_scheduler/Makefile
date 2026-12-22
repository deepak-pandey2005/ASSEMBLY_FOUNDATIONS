NASM ?= nasm

.PHONY: all test clean
all: kernel64_shell.img

kernel64_shell.img: kernel64_shell.asm
	$(NASM) -f bin -w-implicit-abs-deprecated $< -o $@

test: all
	@rm -f serial.out
	@timeout 5 qemu-system-x86_64 -nodefaults -M pc -drive format=raw,file=kernel64_shell.img -device isa-debug-exit,iobase=0xf4,iosize=0x04 -serial file:serial.out -display none -no-reboot || true
	@cat serial.out
	@grep -q "Task B active! Context switch OK" serial.out || { rm -f serial.out; exit 1; }
	@grep -q "Task A resumed cleanly!" serial.out || { rm -f serial.out; exit 1; }
	@grep -q "PIT timer interrupts fired" serial.out || { rm -f serial.out; exit 1; }
	@grep -q "IRETQ + TSS.RSP0 + INT 0x80 verified!" serial.out || { rm -f serial.out; exit 1; }
	@rm -f serial.out
	@echo "[+] Module 49 (64-bit Kernel Shell & Task Scheduler in QEMU) test passed!"

clean:
	rm -f kernel64_shell.img serial.out
