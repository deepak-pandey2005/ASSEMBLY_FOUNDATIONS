/* Side-by-side C epoll reference for Project 02: HTTP/1.1 Server Daemon */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <unistd.h>

static const char HTTP_HTML[] =
    "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n"
    "<!DOCTYPE html><html><body><h1>Assembly Foundations HTTP Server Daemon</h1></body></html>\n";
static const char HTTP_JSON[] =
    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n"
    "{\"status\":\"online\",\"engine\":\"c_epoll_ref\",\"port\":8080}\n";
static const char HTTP_404[] =
    "HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n"
    "404 Not Found - Assembly Foundations Daemon\n";

int main(void) {
    int sfd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(8080), .sin_addr.s_addr = INADDR_ANY };
    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) return 1;
    if (listen(sfd, 128) < 0) return 1;

    int epfd = epoll_create1(0);
    struct epoll_event ev = { .events = EPOLLIN, .data.fd = sfd }, events[64];
    epoll_ctl(epfd, EPOLL_CTL_ADD, sfd, &ev);

    for (;;) {
        int n = epoll_wait(epfd, events, 64, -1);
        for (int i = 0; i < n; i++) {
            int fd = events[i].data.fd;
            if (fd == sfd) {
                int cfd;
                while ((cfd = accept4(sfd, NULL, NULL, SOCK_NONBLOCK)) >= 0) {
                    ev.events = EPOLLIN; ev.data.fd = cfd;
                    epoll_ctl(epfd, EPOLL_CTL_ADD, cfd, &ev);
                }
            } else {
                char buf[2048];
                ssize_t r = read(fd, buf, sizeof(buf) - 1);
                if (r > 0) {
                    buf[r] = 0;
                    const char *resp = HTTP_404; size_t rlen = sizeof(HTTP_404) - 1;
                    if (strncmp(buf, "GET / ", 6) == 0) { resp = HTTP_HTML; rlen = sizeof(HTTP_HTML) - 1; }
                    else if (strncmp(buf, "GET /api/status", 15) == 0) { resp = HTTP_JSON; rlen = sizeof(HTTP_JSON) - 1; }
                    ssize_t w = write(fd, resp, rlen);
                    (void)w;
                }
                epoll_ctl(epfd, EPOLL_CTL_DEL, fd, NULL);
                close(fd);
            }
        }
    }
}
