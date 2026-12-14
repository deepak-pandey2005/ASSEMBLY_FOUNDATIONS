#!/usr/bin/env bash
# ==============================================================================
# Automated Register, Stack & ELF Segment Tracer
# Usage: ./scripts/trace_regs.sh <elf_binary> [num_steps]
# ==============================================================================
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <elf_binary> [num_steps]"
    exit 1
fi

BIN="$1"
STEPS="${2:-5}"

if [ ! -x "$BIN" ]; then
    echo "[-] Binary not found or not executable: $BIN"
    exit 1
fi

echo "=== 1. ELF Program Headers (Segments) ==="
readelf -lW "$BIN" | grep -E "Type|LOAD|Entry" || true

echo ""
echo "=== 2. Entry Disassembly (First 12 Instructions) ==="
objdump -d -M intel "$BIN" | grep -A 14 "<_start>:" || true

echo ""
echo "=== 3. GDB Batch Register & Stack Trace ($STEPS steps from _start) ==="
GDB_CMDS="set pagination off
set disassembly-flavor intel
b *_start
r
info registers rax rbx rcx rdx rsi rdi rbp rsp r8 r9 r10 r11 r12 rip eflags
x/4gx \$rsp
"
for ((i = 1; i <= STEPS; i++)); do
    GDB_CMDS+="si
x/1i \$rip
info registers rax rdi rsi rdx rcx eflags
"
done
GDB_CMDS+="quit
"

gdb -q -batch -ex "$GDB_CMDS" "$BIN" 2>/dev/null || echo "[!] GDB trace exited early (process may have exited)."
