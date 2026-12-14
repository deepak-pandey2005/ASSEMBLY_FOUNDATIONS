NASM      ?= nasm
NASMFLAGS ?= -f elf64 -g -F dwarf -w-implicit-abs-deprecated
LD        ?= ld

.PHONY: all test clean
all: proxy_opt

proxy_opt: proxy_opt.asm
	$(NASM) $(NASMFLAGS) $< -o proxy_opt.o
	$(LD) proxy_opt.o -o $@

test: all
	@python3 -c "import http.server,threading; srv=http.server.HTTPServer(('127.0.0.1',18084),type('H',(http.server.BaseHTTPRequestHandler,),{'do_GET':lambda s:(s.send_response(200),s.end_headers(),s.wfile.write(b'BACKEND_OK')),'log_message':lambda *a:None})); threading.Thread(target=srv.serve_forever,daemon=True).start(); import subprocess,time; p=subprocess.Popen(['./proxy_opt']); time.sleep(0.3); import urllib.request; r=urllib.request.urlopen('http://127.0.0.1:8084/',timeout=2).read(); p.terminate(); srv.shutdown(); assert r==b'BACKEND_OK', r; print('[+] Reverse Proxy relayed BACKEND_OK!')"
	@echo "[+] Project 26 (epoll HTTP Reverse Proxy) test passed!"

clean:
	rm -f *.o proxy_opt
