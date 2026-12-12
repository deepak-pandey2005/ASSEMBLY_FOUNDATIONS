#!/usr/bin/env bash
# ==============================================================================
# Linux x86-64 Syscall Lookup Helper
# Usage: ./scripts/syscall_lookup.sh <name_or_number>
# ==============================================================================
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <syscall_name_or_number>"
    echo "Examples:"
    echo "  $0 write"
    echo "  $0 9"
    echo "  $0 epoll"
    exit 1
fi

QUERY="$1"
UNISTD="/usr/include/x86_64-linux-gnu/asm/unistd_64.h"
[ -f "$UNISTD" ] || UNISTD="/usr/include/asm/unistd_64.h"

echo "=== Linux x86-64 Syscall ABI ==="
echo "  Syscall # : RAX"
echo "  Args 1..6 : RDI, RSI, RDX, R10, R8, R9"
echo "  Return    : RAX (negative -errno on error, -1..-4095)"
echo "  Clobbered : RCX, R11"
echo ""

if [ -f "$UNISTD" ]; then
    if [[ "$QUERY" =~ ^[0-9]+$ ]]; then
        grep -E "^#define __NR_[a-zA-Z0-9_]+[[:space:]]+${QUERY}$" "$UNISTD" || echo "No syscall #$QUERY found."
    else
        grep -iE "^#define __NR_.*${QUERY}" "$UNISTD" | head -n 30 || echo "No syscall matching '$QUERY' found."
    fi
else
    echo "Header unistd_64.h not found; searching docs/reference/syscalls.md..."
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    grep -i "$QUERY" "$(dirname "$SCRIPT_DIR")/docs/reference/syscalls.md" || true
fi
