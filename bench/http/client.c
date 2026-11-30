// A load client: `client PORT CONNECTIONS REQUESTS INFLIGHT`. Opens the
// connections (keep-alive), then sends REQUESTS in all, at most INFLIGHT
// at once, each on an idle connection, through one kqueue. Prints
// requests per second and the latency percentiles.
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

static int64_t now_ns(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static int cmp(const void *a, const void *b) {
  int64_t x = *(const int64_t *)a, y = *(const int64_t *)b;
  return x < y ? -1 : x > y;
}

typedef struct { int fd; int64_t sent; int busy; size_t got; } Conn;

int main(int argc, char **argv) {
  if (argc < 5) return 2;
  int port = atoi(argv[1]), nconn = atoi(argv[2]), total = atoi(argv[3]), inflight = atoi(argv[4]);
  const char *req = "GET / HTTP/1.1\r\nhost: x\r\n\r\n";
  size_t reqlen = strlen(req);
  Conn *cs = calloc((size_t)nconn, sizeof *cs);
  int kq = kqueue();
  for (int i = 0; i < nconn; i++) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {0};
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(0x7f000001);
    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) { perror("connect"); return 1; }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    cs[i].fd = fd;
    struct kevent e;
    EV_SET(&e, fd, EVFILT_READ, EV_ADD, 0, 0, &cs[i]);
    kevent(kq, &e, 1, NULL, 0, NULL);
  }
  int64_t *lat = malloc((size_t)total * sizeof *lat);
  int done = 0, sent = 0, active = 0, next = 0;
  int64_t start = now_ns();
  char buf[65536];
  while (done < total) {
    while (active < inflight && sent < total) {
      for (int tries = 0; tries < nconn; tries++) {
        Conn *c = &cs[next];
        next = (next + 1) % nconn;
        if (!c->busy) {
          if (write(c->fd, req, reqlen) != (ssize_t)reqlen) { perror("write"); return 1; }
          c->busy = 1;
          c->sent = now_ns();
          c->got = 0;
          sent++;
          active++;
          break;
        }
      }
    }
    struct kevent ev[256];
    int n = kevent(kq, NULL, 0, ev, 256, NULL);
    for (int i = 0; i < n; i++) {
      Conn *c = ev[i].udata;
      ssize_t r = read(c->fd, buf, sizeof buf);
      if (r <= 0) { if (r < 0 && errno == EAGAIN) continue; fprintf(stderr, "closed\n"); return 1; }
      // a response ends with its 5-byte body "hello"
      if (c->busy && r >= 5 && !memcmp(buf + r - 5, "hello", 5)) {
        lat[done++] = now_ns() - c->sent;
        c->busy = 0;
        active--;
      }
    }
  }
  int64_t took = now_ns() - start;
  qsort(lat, (size_t)total, sizeof *lat, cmp);
  printf("%d conns: %.1fk req/s, p50 %.2f ms, p99 %.2f ms, max %.2f ms\n", nconn, total / (took / 1e9) / 1000, lat[total / 2] / 1e6, lat[total * 99 / 100] / 1e6, lat[total - 1] / 1e6);
  return 0;
}
