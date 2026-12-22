#!/usr/bin/env python3
"""
Assembly Foundations - Interactive Local Web Dashboard
Features:
  - Live inventory of all 52 tutorials & 27 projects (/api/inventory)
  - Live Test & Benchmark execution (/api/run?kind=projects&name=...&goal=test|bench)
  - README & byte-diagram viewer (/api/readme?kind=projects&name=...)
  - Live GDB CPU Step Debugger (/api/step?kind=tutorials&name=...&steps=6)
Usage: ./scripts/web_dashboard.py [--port 8765]
"""
import argparse
import glob
import html
import http.server
import json
import os
import re
import socketserver
import subprocess
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def get_inventory():
    tuts = [os.path.basename(p) for p in sorted(glob.glob(os.path.join(ROOT, "tutorials/[0-9][0-9]_*")))]
    projs = [os.path.basename(p) for p in sorted(glob.glob(os.path.join(ROOT, "projects/[0-9][0-9]_*")))]
    return {"tutorials": tuts, "projects": projs}


def safe_target_dir(kind, name):
    if kind not in ("projects", "tutorials") or "/" in name or ".." in name:
        return None
    p = os.path.join(ROOT, kind, name)
    return p if os.path.isdir(p) else None


def find_elf_binary(tdir):
    def scan():
        cands = []
        for fn in sorted(os.listdir(tdir)):
            p = os.path.join(tdir, fn)
            if not os.path.isfile(p) or fn.endswith((".sh", ".py", ".o", ".c", ".asm", ".s", ".md", ".img")):
                continue
            if os.access(p, os.X_OK):
                ft = subprocess.run(["file", p], text=True, capture_output=True).stdout
                if "ELF 64-bit" in ft and "x86-64" in ft:
                    cands.append(p)
        for p in cands:
            if not os.path.basename(p).endswith("_ref"):
                return p
        return cands[0] if cands else None

    b = scan()
    if not b:
        subprocess.run(["make", "-s", "-C", tdir, "all"], text=True, capture_output=True, timeout=20)
        b = scan()
    return b


def gdb_step_trace(binary, steps=6):
    steps = max(1, min(int(steps), 16))
    regs_list = "rax rbx rcx rdx rsi rdi rbp rsp rip r8 r9 r10 r11 r12 r13 r14 r15 eflags"
    cmds = [
        "set pagination off",
        "set disassembly-flavor intel",
        "b *_start",
        "r",
        'printf "__STEP_0__\\n"',
        "x/1i $rip",
        f"info registers {regs_list}",
        "x/4gx $rsp",
    ]
    for idx in range(1, steps + 1):
        cmds += [
            f'printf "__STEP_{idx}__\\n"',
            "si",
            "x/1i $rip",
            f"info registers {regs_list}",
            "x/4gx $rsp",
        ]
    cmds.append("quit")
    gdb_args = ["gdb", "-q", "-batch"]
    for c in cmds:
        gdb_args.extend(["-ex", c])
    gdb_args.append(binary)
    res = subprocess.run(
        gdb_args,
        text=True,
        capture_output=True,
        timeout=15,
    )
    parsed_steps = []
    chunks = re.split(r"__STEP_(\d+)__", res.stdout)
    for i in range(1, len(chunks), 2):
        step_idx = int(chunks[i])
        blk = chunks[i + 1]
        if "Program terminated" in blk or "exited normally" in blk:
            parsed_steps.append({"step": step_idx, "terminated": True, "raw": blk.strip()})
            break
        insn_m = re.search(r"=>\s*(0x[0-9a-fA-F]+[^:]*):\s*(.+)", blk)
        regs = {}
        for rm in re.finditer(r"^([a-z0-9]+)\s+(0x[0-9a-fA-F]+)", blk, re.MULTILINE):
            regs[rm.group(1)] = rm.group(2)
        eflags_m = re.search(r"^eflags\s+(0x[0-9a-fA-F]+)\s+\[([^\]]*)\]", blk, re.MULTILINE)
        stack = re.findall(r"^0x[0-9a-fA-F]+:\s+(.+)$", blk, re.MULTILINE)
        parsed_steps.append({
            "step": step_idx,
            "rip": insn_m.group(1) if insn_m else regs.get("rip", "?"),
            "insn": insn_m.group(2).strip() if insn_m else "?",
            "regs": regs,
            "eflags": eflags_m.group(1) if eflags_m else regs.get("eflags", "?"),
            "flags": eflags_m.group(2).strip() if eflags_m else "",
            "stack": stack,
        })
    return {
        "binary": os.path.relpath(binary, ROOT),
        "steps": parsed_steps,
        "stderr": res.stderr.strip(),
    }


class Handler(http.server.BaseHTTPRequestHandler):
    def send_json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        qs = urllib.parse.parse_qs(parsed.query)
        inv = get_inventory()

        if parsed.path == "/api/inventory":
            return self.send_json(200, inv)

        if parsed.path == "/api/run":
            kind = qs.get("kind", [""])[0]
            name = qs.get("name", [""])[0]
            goal = qs.get("goal", ["test"])[0]
            if goal not in ("test", "bench", "all", "clean"):
                return self.send_json(400, {"error": "invalid goal"})
            tdir = safe_target_dir(kind, name)
            if not tdir:
                return self.send_json(404, {"error": "target not found"})
            r = subprocess.run(["make", "-C", tdir, goal], text=True, capture_output=True, timeout=30)
            return self.send_json(200, {"rc": r.returncode, "stdout": r.stdout, "stderr": r.stderr})

        if parsed.path == "/api/readme":
            kind = qs.get("kind", [""])[0]
            name = qs.get("name", [""])[0]
            tdir = safe_target_dir(kind, name)
            if not tdir or not os.path.exists(os.path.join(tdir, "README.md")):
                return self.send_json(404, {"error": "README not found"})
            txt = open(os.path.join(tdir, "README.md")).read()
            return self.send_json(200, {"markdown": txt})

        if parsed.path == "/api/step":
            kind = qs.get("kind", [""])[0]
            name = qs.get("name", [""])[0]
            steps = qs.get("steps", ["6"])[0]
            tdir = safe_target_dir(kind, name)
            if not tdir:
                return self.send_json(404, {"error": "target not found"})
            binary = find_elf_binary(tdir)
            if not binary:
                return self.send_json(404, {"error": "no x86-64 ELF64 binary found in target (bare-metal or cross-arch target)"})
            return self.send_json(200, gdb_step_trace(binary, steps=steps))

        def render_list(kind, items):
            rows = []
            for it in items:
                e = html.escape(it)
                rows.append(
                    f"<li><code>{e}</code> "
                    f"<button onclick=\"runGoal('{kind}','{e}','test')\">Test</button> "
                    f"<button onclick=\"runGoal('{kind}','{e}','bench')\">Bench</button> "
                    f"<button onclick=\"stepCpu('{kind}','{e}')\">Step CPU</button> "
                    f"<button onclick=\"viewDoc('{kind}','{e}')\">Docs</button></li>"
                )
            return "\n".join(rows)

        page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>Assembly Foundations Web UI</title>
<style>body{{font-family:system-ui;background:#0d1117;color:#c9d1d9;margin:24px}}
h1,h2{{color:#58a6ff}}.grid{{display:grid;grid-template-columns:1fr 1fr;gap:20px}}
.card{{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:16px}}
button{{background:#21262d;color:#c9d1d9;border:1px solid #30363d;border-radius:4px;padding:2px 8px;cursor:pointer;margin-left:4px}}
button:hover{{border-color:#58a6ff}} pre{{background:#010409;padding:12px;border-radius:6px;overflow:auto;max-height:420px}}
.chg{{color:#3fb950;font-weight:bold}} code{{color:#79c0ff}} li{{margin:6px 0}}</style></head><body>
<h1>Assembly Foundations — Interactive Web Dashboard</h1>
<p><b>{len(inv['tutorials'])}</b> Tutorial Modules &bull; <b>{len(inv['projects'])}</b> Standalone Projects
 &nbsp;|&nbsp; Step Count: <input id="steps" type="number" min="1" max="16" value="6" style="width:52px;background:#0d1117;color:#c9d1d9;border:1px solid #30363d;padding:2px 6px"></p>
<div class="card" style="margin-bottom:20px"><h3>Live CPU / Output Inspector</h3><pre id="out">Click Test, Bench, Step CPU, or Docs on any module or project.</pre></div>
<div class="grid">
<div class="card"><h2>Standalone Projects</h2><ul>{render_list('projects', inv['projects'])}</ul></div>
<div class="card"><h2>Tutorial Modules</h2><ul>{render_list('tutorials', inv['tutorials'])}</ul></div>
</div>
<script>
async function runGoal(kind,name,goal){{
  document.getElementById('out').textContent='Running make '+goal+' on '+kind+'/'+name+'...';
  const r=await fetch('/api/run?kind='+kind+'&name='+name+'&goal='+goal);
  const d=await r.json();
  document.getElementById('out').textContent='[exit '+d.rc+']\\n'+(d.stdout||'')+(d.stderr||'');
}}
async function viewDoc(kind,name){{
  const r=await fetch('/api/readme?kind='+kind+'&name='+name);
  const d=await r.json();
  document.getElementById('out').textContent=d.markdown||d.error;
}}
async function stepCpu(kind,name){{
  const n=document.getElementById('steps').value||6;
  document.getElementById('out').textContent='Tracing '+n+' CPU instructions via GDB on '+kind+'/'+name+'...';
  const r=await fetch('/api/step?kind='+kind+'&name='+name+'&steps='+n);
  const d=await r.json();
  if(d.error){{ document.getElementById('out').textContent='Error: '+d.error; return; }}
  let lines=['Binary: '+d.binary+' ('+d.steps.length+' snapshots)\\n'];
  let prev={{}};
  for(const s of d.steps){{
    if(s.terminated){{ lines.push('[Step '+s.step+'] Program exited.'); break; }}
    lines.push('--- Step '+s.step+' | RIP='+s.rip+' | Insn: '+s.insn+' | RFLAGS=['+(s.flags||s.eflags)+'] ---');
    const rk=['rax','rbx','rcx','rdx','rsi','rdi','rsp','rbp','r8','r9','r10','r11'];
    let row='';
    for(const k of rk){{
      const v=s.regs[k]||'?';
      const mark=(prev[k]&&prev[k]!==v)?'*':' ';
      row+=k.toUpperCase().padEnd(4)+mark+v.padEnd(18)+' ';
    }}
    lines.push(row);
    if(s.stack && s.stack.length) lines.push('  [RSP] '+s.stack[0]);
    prev=s.regs;
  }}
  document.getElementById('out').textContent=lines.join('\\n');
}}
</script></body></html>""".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(page)

    def log_message(self, fmt, *args):
        pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.TCPServer(("127.0.0.1", args.port), Handler) as srv:
        print(f"[+] Web Dashboard running at http://127.0.0.1:{args.port}")
        srv.serve_forever()


if __name__ == "__main__":
    main()
