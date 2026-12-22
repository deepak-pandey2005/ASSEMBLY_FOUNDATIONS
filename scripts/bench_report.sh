#!/usr/bin/env bash
# ==============================================================================
# Assembly Foundations - Automated Markdown Benchmark & ELF Size Reporter
# Usage: ./scripts/bench_report.sh [--write docs/BENCHMARKS.md]
# ==============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_FILE=""
if [ "${1:-}" = "--write" ]; then
    OUT_FILE="${2:-$ROOT_DIR/docs/BENCHMARKS.md}"
fi

emit_report() {
    echo "# Assembly Foundations — Benchmark & ELF Size Report"
    echo ""
    echo "_Generated automatically by \`scripts/bench_report.sh\` on $(date -u '+%Y-%m-%d %H:%M UTC') using $(uname -m)._"
    echo ""
    echo "## 1. Benchmark Comparison (\`unopt\` vs \`opt\` vs \`gcc -O3 ref\`)"
    echo ""
    echo "| Project | Binary / Engine | Result |"
    echo "| :--- | :--- | :--- |"

    for proj_dir in "$ROOT_DIR"/projects/*/; do
        [ -d "$proj_dir" ] || continue
        proj=$(basename "$proj_dir")
        if grep -q "^bench:" "$proj_dir/Makefile" 2>/dev/null; then
            out=$(make -s -C "$proj_dir" bench 2>/dev/null || true)
            while IFS= read -r line; do
                clean=$(echo "$line" | sed -r 's/\x1B\[[0-9;]*[mK]//g' | xargs || true)
                [ -z "$clean" ] && continue
                if echo "$clean" | grep -qE "ms|us|runs|total=|^[a-zA-Z0-9_.-]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+$"; then
                    if echo "$clean" | grep -qE "^BINARY|^---"; then
                        continue
                    fi
                    bname=$(echo "$clean" | awk '{print $1}')
                    if echo "$clean" | grep -qE "^[a-zA-Z0-9_.-]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+$"; then
                        iters=$(echo "$clean" | awk '{print $2}')
                        avg_us=$(echo "$clean" | awk '{print $3}')
                        rest="${iters} runs, avg = ${avg_us} us"
                    else
                        rest=$(echo "$clean" | cut -d' ' -f2- | xargs)
                    fi
                    echo "| \`$proj\` | \`$bname\` | $rest |"
                fi
            done <<< "$out"
        fi
    done

    echo ""
    echo "## 2. Project ELF64 Binary & Section Sizes"
    echo ""
    echo "| Binary | File (B) | .text (B) | .data (B) | .bss (B) |"
    echo "| :--- | ---: | ---: | ---: | ---: |"

    while IFS= read -r -d '' bin; do
        if file "$bin" 2>/dev/null | grep -q "ELF"; then
            fsize=$(stat -c%s "$bin")
            read -r t_sz d_sz b_sz _ < <(size "$bin" 2>/dev/null | awk 'NR==2 {print $1, $2, $3, $4}' || echo "0 0 0 0")
            rel="${bin#"$ROOT_DIR"/}"
            echo "| \`$rel\` | $fsize | ${t_sz:-0} | ${d_sz:-0} | ${b_sz:-0} |"
        fi
    done < <(find "$ROOT_DIR/projects" -maxdepth 2 -type f -executable -not -name '*.sh' -print0 | sort -z)
}

if [ -n "$OUT_FILE" ]; then
    emit_report > "$OUT_FILE"
    echo "[+] Wrote benchmark & ELF size report to $OUT_FILE"
else
    emit_report
fi
