#!/usr/bin/env python3
"""
Assembly Foundations - Interactive Local Web Dashboard
Features:
  - Live inventory of all 52 tutorials & 26 projects (/api/inventory)
  - Live Test & Benchmark execution (/api/run?kind=projects&name=...&goal=test|bench)
  - README & byte-diagram viewer (/api/readme?kind=projects&name=...)
Usage: ./scripts/web_dashboard.py [--port 8765]
"""
import argparse
import glob
import html
import http.server
import json
import os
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

        def render_list(kind, items):
            rows = []
            for it in items:
                e = html.escape(it)
                rows.append(
                    f"<li><code>{e}</code> "
                    f"<button onclick=\"runGoal('{kind}','{e}','test')\">Test</button> "
                    f"<button onclick=\"runGoal('{kind}','{e}','bench')\">Bench</button> "
                    f"<button onclick=\"viewDoc('{kind}','{e}')\">Docs</button></li>"
                )
            return "\n".join(rows)

        page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>Assembly Foundations Web UI</title>
<style>body{{font-family:system-ui;background:#0d1117;color:#c9d1d9;margin:24px}}
h1,h2{{color:#58a6ff}}.grid{{display:grid;grid-template-columns:1fr 1fr;gap:20px}}
.card{{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:16px}}
button{{background:#21262d;color:#c9d1d9;border:1px solid #30363d;border-radius:4px;padding:2px 8px;cursor:pointer;margin-left:4px}}
button:hover{{border-color:#58a6ff}} pre{{background:#010409;padding:12px;border-radius:6px;overflow:auto;max-height:360px}}
code{{color:#79c0ff}} li{{margin:6px 0}}</style></head><body>
<h1>Assembly Foundations — Interactive Web Dashboard</h1>
<p><b>{len(inv['tutorials'])}</b> Tutorial Modules &bull; <b>{len(inv['projects'])}</b> Standalone Projects</p>
<div class="card" style="margin-bottom:20px"><h3>Live Output</h3><pre id="out">Click Test, Bench, or Docs on any module or project.</pre></div>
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
