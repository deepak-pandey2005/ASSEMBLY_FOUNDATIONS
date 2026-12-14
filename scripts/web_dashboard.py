#!/usr/bin/env python3
"""
Assembly Foundations - Local Web Dashboard (Python stdlib http.server)
Usage: ./scripts/web_dashboard.py [--port 8765]
"""
import argparse
import glob
import html
import http.server
import json
import os
import socketserver

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def get_inventory():
    tuts = [os.path.basename(p) for p in sorted(glob.glob(os.path.join(ROOT, "tutorials/[0-9][0-9]_*")))]
    projs = [os.path.basename(p) for p in sorted(glob.glob(os.path.join(ROOT, "projects/[0-9][0-9]_*")))]
    return {"tutorials": tuts, "projects": projs}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        inv = get_inventory()
        if self.path == "/api/inventory":
            body = json.dumps(inv).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(body)
            return

        tut_li = "".join(f"<li><code>{html.escape(t)}</code></li>" for t in inv["tutorials"])
        proj_li = "".join(f"<li><code>{html.escape(p)}</code></li>" for p in inv["projects"])
        page = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>Assembly Foundations Web UI</title>
<style>body{{font-family:system-ui;background:#0d1117;color:#c9d1d9;margin:32px}}
h1,h2{{color:#58a6ff}}.grid{{display:grid;grid-template-columns:1fr 1fr;gap:24px}}
.card{{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:16px}}
code{{color:#79c0ff}}</style></head><body>
<h1>Assembly Foundations — Local Curriculum &amp; Project Dashboard</h1>
<p>Total: <b>{len(inv['tutorials'])}</b> Tutorial Modules &bull; <b>{len(inv['projects'])}</b> Standalone Projects</p>
<div class="grid">
<div class="card"><h2>Standalone Projects</h2><ul>{proj_li}</ul></div>
<div class="card"><h2>Tutorial Modules</h2><ul>{tut_li}</ul></div>
</div></body></html>""".encode()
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
    with socketserver.TCPServer(("127.0.0.1", args.port), Handler) as srv:
        print(f"[+] Web Dashboard running at http://127.0.0.1:{args.port}")
        srv.serve_forever()


if __name__ == "__main__":
    main()
