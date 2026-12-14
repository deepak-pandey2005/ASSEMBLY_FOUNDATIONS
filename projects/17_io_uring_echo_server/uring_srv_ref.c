/* Side-by-side C reference for Project 17: Non-blocking epoll Echo Server */
#define _GNU_SOURCE
#include <netinet/in.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <unistd.h>

int main(void) {
    int sfd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0), opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(8082), .sin_addr.s_addr = INADDR_ANY };
    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) return 1;
    listen(sfd, 128);
    int epfd = epoll_create1(0);
    struct epoll_event ev = { .events = EPOLLIN, .data.fd = sfd }, events[32];
    epoll_ctl(epfd, EPOLL_CTL_ADD, sfd, &ev);
    for (;;) {
        int n = epoll_wait(epfd, events, 32, -1);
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
                ssize_t r = read(fd, buf, sizeof(buf));
                if (r > 0) { ssize_t w = write(fd, buf, (size_t)r); (void)w; }
                epoll_ctl(epfd, EPOLL_CTL_DEL, fd, NULL);
                close(fd);
            }
        }
    }
}
