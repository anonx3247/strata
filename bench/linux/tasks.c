// Drives runtime.c's scheduler from C, without compiled Strata code: tasks
// on carriers (the context switch), channels, timers, descriptors through
// the carrier's poller (epoll on Linux, kqueue on macOS), and placement.
// Built with the runtime: `cc -O2 -pthread tasks.c ../../runtime/runtime.c`.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct End End;
void *strata_scope_begin(void);
void strata_scope_end(void *s);
void *strata_task_begin(void *clo, void (*run)(void *, void *), void (*drop)(void *), void *fail, End **shares, int64_t nshares);
void *strata_await(void *h);
void strata_task_drop(void *h);
End *strata_channel_new(int64_t cap, void (*drop)(int64_t), End **rx);
_Bool strata_channel_send(End *e, int64_t v);
_Bool strata_channel_recv(End *e, int64_t *out);
void strata_channel_close(End *e);
void strata_host_sleep(int64_t ns);
void strata_next_task_place(int64_t code);
int64_t strata_carriers(void);
uint64_t std_net_connect(const char *host, int32_t port);
uint64_t std_net_listen(const char *host, int32_t port, int32_t backlog);
uint64_t std_net_accept(uint64_t h);
int32_t std_net_local_port(uint64_t h);
int64_t std_net_read_exact_bytes(uint64_t h, int64_t n);
uint8_t std_net_byte(int64_t i);
_Bool std_net_write(uint64_t h, const char *text, size_t n);
void std_net_close(uint64_t h);

// what core.rt gives a program, here from malloc
void *strata_heap_alloc(int64_t n) { return calloc(1, (size_t)n); }

static int64_t now_ns(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

// A closure as compiled code makes one: its count (before the address the
// code holds), a word, its drop, then what it holds.
#define CLOSURE int64_t count; int64_t head; void (*drop)(void *)
#define HELD(T, clo) ((T *)((int64_t *)(clo) - 1))
#define AS_CLOSURE(x) ((void *)&(x).head)
static void nothing(void *clo) { (void)clo; }

typedef struct { CLOSURE; End *tx; int64_t i; } Sender;
static void send_one(void *clo, void *out) {
  Sender *s = HELD(Sender, clo);
  strata_channel_send(s->tx, s->i * s->i);
  *(int64_t *)out = (int64_t)(uintptr_t)pthread_self();
}

typedef struct { CLOSURE; End *in, *out; int64_t n; } Echo;
typedef struct { CLOSURE; int64_t ms; } Sleep;
static void echo(void *clo, void *out) {
  Echo *e = HELD(Echo, clo);
  int64_t v;
  for (int64_t i = 0; i < e->n; i++) {
    strata_channel_recv(e->in, &v);
    strata_channel_send(e->out, v + 1);
  }
  *(int64_t *)out = 0;
}

static void sleeper(void *clo, void *out) {
  int64_t ms = HELD(Sleep, clo)->ms, t0 = now_ns();
  strata_host_sleep(ms * 1000000);
  *(int64_t *)out = (now_ns() - t0) / 1000000;
}

typedef struct { CLOSURE; uint64_t listener; } Server;
static void serve_one(void *clo, void *out) {
  Server *s = HELD(Server, clo);
  uint64_t c = std_net_accept(s->listener);
  int64_t n = std_net_read_exact_bytes(c, 5);
  char got[6] = {0};
  for (int64_t i = 0; i < n && i < 5; i++) got[i] = (char)std_net_byte(i);
  std_net_write(c, got, 5);
  std_net_close(c);
  *(int64_t *)out = n;
}

int main(void) {
  int failures = 0;
  printf("carriers: %lld\n", (long long)strata_carriers());
  // 1. a thousand tasks send to one channel; the threads they ran on
  {
    void *scope = strata_scope_begin();
    End *rx;
    End *tx = strata_channel_new(1000, NULL, &rx);
    enum { N = 1000 };
    static Sender s[N];
    void *h[N];
    for (int i = 0; i < N; i++) {
      s[i] = (Sender){1 << 40, 0, nothing, tx, i};
      h[i] = strata_task_begin(AS_CLOSURE(s[i]), send_one, nothing, NULL, NULL, 0);
    }
    int64_t sum = 0, v;
    int missed = 0;
    for (int i = 0; i < N; i++) {
      v = 0;
      if (!strata_channel_recv(rx, &v)) missed++;
      sum += v;
    }
    if (missed) printf("recv gave nothing %d times\n", missed);
    int64_t threads[64];
    int nthreads = 0;
    for (int i = 0; i < N; i++) {
      int64_t t = *(int64_t *)strata_await(h[i]);
      int seen = 0;
      for (int j = 0; j < nthreads; j++) seen |= threads[j] == t;
      if (!seen && nthreads < 64) threads[nthreads++] = t;
    }
    strata_channel_close(tx);
    strata_scope_end(scope);
    int64_t want = (int64_t)(N - 1) * N * (2 * N - 1) / 6;
    printf("1000 tasks: sum %s (%lld), on %d threads\n", sum == want ? "right" : "WRONG", (long long)sum, nthreads);
    failures += sum != want;
  }
  // 2. round trips with a task on this carrier (Here), then on another
  for (int place = -2; place <= 1; place += 3) {
    void *scope = strata_scope_begin();
    End *in_rx, *out_rx;
    End *in_tx = strata_channel_new(0, NULL, &in_rx), *out_tx = strata_channel_new(0, NULL, &out_rx);
    static Echo e;
    e = (Echo){1 << 40, 0, nothing, in_rx, out_tx, 100000};
    strata_next_task_place(place);
    void *h = strata_task_begin(AS_CLOSURE(e), echo, nothing, NULL, NULL, 0);
    int64_t t0 = now_ns(), v = 0, bad = 0;
    for (int64_t i = 0; i < e.n; i++) {
      strata_channel_send(in_tx, i);
      strata_channel_recv(out_rx, &v);
      bad += v != i + 1;
    }
    int64_t took = now_ns() - t0;
    strata_await(h);
    strata_channel_close(in_tx);
    strata_channel_close(out_tx);
    strata_scope_end(scope);
    printf("round trip %s: %s, %.2f us each\n", place == -2 ? "on one carrier" : "between carriers", bad ? "WRONG" : "right", took / 1e3 / e.n);
    failures += bad != 0;
  }
  // 3. timers: 100 tasks sleep 20 ms at once
  {
    void *scope = strata_scope_begin();
    void *h[100];
    int64_t t0 = now_ns();
    static Sleep sl[100];
    for (int i = 0; i < 100; i++) {
      sl[i] = (Sleep){1 << 40, 0, nothing, 20};
      h[i] = strata_task_begin(AS_CLOSURE(sl[i]), sleeper, nothing, NULL, NULL, 0);
    }
    int64_t worst = 0;
    for (int i = 0; i < 100; i++) {
      int64_t ms = *(int64_t *)strata_await(h[i]);
      if (ms > worst) worst = ms;
    }
    strata_scope_end(scope);
    int64_t all = (now_ns() - t0) / 1000000;
    printf("100 sleeps of 20 ms: all done in %lld ms (each at least 20: %s)\n", (long long)all, worst >= 20 ? "yes" : "NO");
    failures += worst < 20 || all > 500;
  }
  // 4. descriptors: a task accepts and echoes 5 bytes, waiting in the poller
  {
    uint64_t l = std_net_listen("127.0.0.1", 0, 16);
    int32_t port = std_net_local_port(l);
    void *scope = strata_scope_begin();
    static Server sv;
    sv = (Server){1 << 40, 0, nothing, l};
    void *h = strata_task_begin(AS_CLOSURE(sv), serve_one, nothing, NULL, NULL, 0);
    strata_host_sleep(5000000);
    uint64_t c = std_net_connect("127.0.0.1", port);
    std_net_write(c, "hello", 5);
    int64_t n = std_net_read_exact_bytes(c, 5);
    char got[6] = {0};
    for (int64_t i = 0; i < n && i < 5; i++) got[i] = (char)std_net_byte(i);
    int64_t served = *(int64_t *)strata_await(h);
    std_net_close(c);
    std_net_close(l);
    strata_scope_end(scope);
    printf("socket echo through the poller: %s (served %lld bytes)\n", !strcmp(got, "hello") ? "right" : "WRONG", (long long)served);
    failures += strcmp(got, "hello") != 0;
  }
  // 5. OwnThread: a task on a thread of its own
  {
    void *scope = strata_scope_begin();
    static Sender s;
    End *rx;
    End *tx = strata_channel_new(1, NULL, &rx);
    s = (Sender){1 << 40, 0, nothing, tx, 3};
    strata_next_task_place(-3);
    void *h = strata_task_begin(AS_CLOSURE(s), send_one, nothing, NULL, NULL, 0);
    int64_t v;
    strata_channel_recv(rx, &v);
    int64_t t = *(int64_t *)strata_await(h);
    strata_channel_close(tx);
    strata_scope_end(scope);
    printf("OwnThread: %s, on another thread: %s\n", v == 9 ? "right" : "WRONG", t != (int64_t)(uintptr_t)pthread_self() ? "yes" : "NO");
    failures += v != 9;
  }
  // 6. what a task costs to start and end: on a carrier, and on a thread of its own
  for (int place = -2; place >= -3; place--) {
    enum { M = 2000 };
    static Sleep sl[M];
    int64_t t0 = now_ns();
    for (int i = 0; i < M; i++) {
      void *scope = strata_scope_begin();
      sl[i] = (Sleep){1 << 40, 0, nothing, 0};
      strata_next_task_place(place);
      void *h = strata_task_begin(AS_CLOSURE(sl[i]), sleeper, nothing, NULL, NULL, 0);
      strata_await(h);
      strata_scope_end(scope);
    }
    printf("start and end a task %s: %.1f us each\n", place == -2 ? "Here" : "on its own thread", (now_ns() - t0) / 1e3 / M);
  }
  printf("%s\n", failures ? "FAILED" : "all right");
  return failures != 0;
}

// (core.rt's, for values crossing to a task: nothing to copy here)
void *strata_cross_flat(void *p, _Bool own) {
  (void)own;
  return p;
}
_Bool strata_freezing(void) { return 0; }
