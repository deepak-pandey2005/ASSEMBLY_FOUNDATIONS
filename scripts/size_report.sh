#!/usr/bin/env bash
# ==============================================================================
# ELF Binary Size & Section Breakdown Reporter
# Usage: ./scripts/size_report.sh [directory]
# ==============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${1:-$ROOT_DIR}"

printf "%-42s %10s %10s %10s %10s\n" "BINARY" "FILE(B)" ".text(B)" ".data(B)" ".bss(B)"
printf "%-42s %10s %10s %10s %10s\n" "------------------------------------------" "----------" "----------" "----------" "----------"

while IFS= read -r -d '' bin; do
    if file "$bin" 2>/dev/null | grep -q "ELF"; then
        fsize=$(stat -c%s "$bin")
        # Parse `size` output (text data bss dec hex filename)
        read -r t_sz d_sz b_sz _ < <(size "$bin" 2>/dev/null | awk 'NR==2 {print $1, $2, $3, $4}' || echo "0 0 0 0")
        rel="${bin#"$ROOT_DIR"/}"
        printf "%-42s %10s %10s %10s %10s\n" "$rel" "$fsize" "${t_sz:-0}" "${d_sz:-0}" "${b_sz:-0}"
    fi
done < <(find "$TARGET_DIR" -maxdepth 4 -type f -executable -not -path '*/.git/*' -not -name '*.sh' -not -name '*.py' -print0 | sort -z)
