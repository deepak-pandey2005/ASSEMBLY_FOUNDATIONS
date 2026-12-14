# Project 26: Pure Assembly `epoll` HTTP Reverse Proxy

Listens on `0.0.0.0:8084` via non-blocking `epoll` and forwards incoming HTTP requests to upstream `127.0.0.1:18084`, relaying responses back to clients.
