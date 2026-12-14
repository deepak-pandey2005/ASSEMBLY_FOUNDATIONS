#!/usr/bin/env python3
"""
Assembly Foundations - Interactive TUI & HTML Register/Benchmark Visualizer
Usage:
  ./scripts/asm_visualizer.py --bin <elf_binary> [--steps 4]
  ./scripts/asm_visualizer.py --html <output.html> [--bench]
"""
import argparse
import html
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def run_cmd(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)


def tui_inspect(binary, steps=4):
    if not os.path.exists(binary):
        print(f"[-] Binary not found: {binary}", file=sys.stderr)
        sys.exit(1)

    c_cyan, c_green, c_yellow, c_bold, c_reset = (
        "\033[1;36m", "\033[1;32m", "\033[1;33m", "\033[1m", "\033[0m"
    )
    print(f"{c_cyan}{'=' * 72}{c_reset}")
    print(f"{c_bold}  ASSEMBLY VISUALIZER :: {os.path.relpath(binary, ROOT)}{c_reset}")
    print(f"{c_cyan}{'=' * 72}{c_reset}")

    sz = run_cmd(["size", binary])
    print(f"\n{c_yellow}[1] ELF Section Sizes:{c_reset}")
    print(sz.stdout.strip())

    ph = run_cmd(["readelf", "-lW", binary])
    print(f"\n{c_yellow}[2] Program Headers (PT_LOAD):{c_reset}")
    for line in ph.stdout.splitlines():
        if any(k in line for k in ("Entry", "Type", "LOAD", "DYNAMIC")):
            print(" ", line)

    dis = run_cmd(["objdump", "-d", "-M", "intel", binary])
    print(f"\n{c_yellow}[3] Disassembly (Entry):{c_reset}")
    lines = dis.stdout.splitlines()
    for i, line in enumerate(lines):
        if "<_start>:" in line:
            for sub in lines[i : i + 12]:
                print(" ", sub)
            break

    gdb_script = (
        "set pagination off\nset disassembly-flavor intel\n"
        "b *_start\nr\ninfo registers rax rbx rcx rdx rsi rdi rbp rsp rip eflags\nx/4gx $rsp\n"
    )
    for _ in range(steps):
        gdb_script += "si\nx/1i $rip\ninfo registers rax rdi rsi rdx rcx eflags\n"
    gdb_script += "quit\n"
    g = run_cmd(["gdb", "-q", "-batch", "-ex", gdb_script, binary])
    print(f"\n{c_green}[4] GDB Register & Stack Trace:{c_reset}")
    for line in g.stdout.splitlines()[:45]:
        print(" ", line)


def collect_benchmarks(do_bench):
    rows = []
    if not do_bench:
        return rows
    b = run_cmd(["bash", os.path.join(ROOT, "scripts", "bench.sh")], cwd=ROOT)
    cur_proj = None
    for line in b.stdout.splitlines():
        m_proj = re.search(r"Benchmarking\s+(\S+)\.\.\.", line)
        if m_proj:
            cur_proj = m_proj.group(1)
            continue
        m_val = re.match(r"\s*(\S+)\s+.*?=\s+(\d+)\s+ms", line)
        if m_val and cur_proj:
            rows.append((cur_proj, m_val.group(1), int(m_val.group(2))))
    return rows


def collect_elf_sizes():
    entries = []
    for sub in ("projects", "tutorials"):
        base = os.path.join(ROOT, sub)
        for dp, _, fns in os.walk(base):
            for fn in sorted(fns):
                p = os.path.join(dp, fn)
                if fn.endswith((".sh", ".py", ".o", ".c", ".asm", ".md")) or not os.access(p, os.X_OK):
                    continue
                ft = run_cmd(["file", p]).stdout
                if "ELF" in ft:
                    sz = run_cmd(["size", p]).stdout.splitlines()
                    if len(sz) >= 2:
                        cols = sz[1].split()
                        entries.append((os.path.relpath(p, ROOT), os.path.getsize(p), int(cols[0]), int(cols[1]), int(cols[2])))
    return sorted(entries)[:80]


def generate_html(out_path, do_bench):
    bench_rows = collect_benchmarks(do_bench)
    elf_rows = collect_elf_sizes()
    max_ms = max((r[2] for r in bench_rows), default=1)

    bench_html = ""
    for proj, name, ms in bench_rows:
        pct = int((ms / max_ms) * 100) if max_ms else 0
        color = "#3fb950" if "_opt" in name else ("#58a6ff" if "_ref" in name else "#d29922")
        bench_html += (
            f"<tr><td>{html.escape(proj)}</td><td><code>{html.escape(name)}</code></td>"
            f"<td>{ms} ms</td><td><div class='bar' style='width:{pct}%;background:{color}'></div></td></tr>\n"
        )

    elf_html = "".join(
        f"<tr><td><code>{html.escape(p)}</code></td><td>{fs}</td><td>{t}</td><td>{d}</td><td>{b}</td></tr>\n"
        for p, fs, t, d, b in elf_rows
    )

    doc = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Assembly Foundations Dashboard</title>
<style>
body{{font-family:system-ui,sans-serif;background:#0d1117;color:#c9d1d9;margin:32px;}}
h1,h2{{color:#58a6ff;}} table{{border-collapse:collapse;width:100%;margin-bottom:32px;}}
th,td{{border:1px solid #30363d;padding:8px 12px;text-align:left;font-size:14px;}}
th{{background:#161b22;}} .bar{{height:14px;border-radius:4px;min-width:4px;}}
code{{color:#79c0ff;}}
</style></head><body>
<h1>Assembly Foundations — Performance &amp; ELF Dashboard</h1>
<h2>Benchmark Results (unopt vs opt vs C -O3)</h2>
<table><tr><th>Project</th><th>Binary</th><th>Time</th><th>Relative</th></tr>
{bench_html if bench_html else "<tr><td colspan='4'>Run with --bench to populate live timings.</td></tr>"}
</table>
<h2>ELF Binary &amp; Section Breakdown</h2>
<table><tr><th>Binary</th><th>File (B)</th><th>.text (B)</th><th>.data (B)</th><th>.bss (B)</th></tr>
{elf_html if elf_html else "<tr><td colspan='5'>No built ELF binaries found; run make projects first.</td></tr>"}
</table></body></html>"""
    with open(out_path, "w") as f:
        f.write(doc)
    print(f"[+] Wrote HTML dashboard to {out_path} ({len(bench_rows)} bench rows, {len(elf_rows)} ELF binaries)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", help="ELF binary to inspect in TUI mode")
    ap.add_argument("--steps", type=int, default=4, help="GDB single-steps")
    ap.add_argument("--html", help="Output HTML dashboard path")
    ap.add_argument("--bench", action="store_true", help="Run benchmarks for HTML report")
    args = ap.parse_args()

    if args.bin:
        tui_inspect(args.bin, args.steps)
    elif args.html:
        generate_html(args.html, args.bench)
    else:
        ap.print_help()


if __name__ == "__main__":
    main()
