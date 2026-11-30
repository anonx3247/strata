// The C runtime of compiled Strata programs, linked with the code `strata
// build` emits: memory, faults, tasks and channels, the host operations, and
// the C versions of what core.rt provides in Strata.
//
// Memory is reference-counted (Perceus, as in Koka and Lean). Every object
// has a count word just before it, so the layouts below start at the
// object's pointer as if the count weren't there. Constants in the IR have a
// count of 0, which never changes, so they are never freed. The generated
// code does the counting: `strata_dup`, `strata_release`, then its own drop
// of the object's contents and `strata_free`. Objects never form cycles,
// since values never change once built.

#ifdef STRATA_WASM
// A WebAssembly module (`strata build --target wasm64`): no C library, the
// few functions this file needs from one in runtime/wasm.h and wasm.c.
#include "wasm.h"
#else
#ifdef __linux__
#define _GNU_SOURCE  // pthread_getattr_np
#endif
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <errno.h>
#include <float.h>
#include <math.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#endif  // STRATA_WASM

// A string: its length in bytes, then its UTF-8 bytes (not NUL-terminated).
// String literals are laid out the same way as constants in the IR.
typedef struct {
  int64_t len;
  char bytes[];
} Str;

#ifdef STRATA_WASM
// (the faults' and the system's sections are left out of a module: these
// come from wasm.c)
_Noreturn void strata_fault(int32_t kind, Str *msg);
_Bool strata_soft_fault(int64_t kind, Str *msg);
#define soft_fault(kind, msg) strata_soft_fault(kind, msg)
static char *cstr(Str *s);
static int64_t no_str_words[2] = {0, 0};
#define NO_STR ((Str *)&no_str_words[1])
#endif

// Fault kinds, in the order of the IR's constants.
static const char *KINDS[] = {"Refinement", "Requires", "Ensures", "Assert", "Runtime", "Hole", "Limit"};

// ---- memory ----

#if defined(STRATA_WASM)
#define usable_size malloc_usable_size
#elif defined(__APPLE__)
#include <malloc/malloc.h>
#define usable_size malloc_size
#else
#include <malloc.h>
#define usable_size malloc_usable_size
#endif

#ifndef STRATA_CORE_RT
static int64_t allocated, freed;
static pthread_mutex_t made_lock = PTHREAD_MUTEX_INITIALIZER;
#endif

// While a task runs (`spawn`), each thread allocates from its own free
// lists. No object is counted by two threads: what crosses to a task (its
// captures, what is sent on a channel, a result awaited after its handle
// crossed) is moved when held once, else copied, or frozen (never counted
// again) while the program asks for that (core.rt's `strata_cross_block`,
// `strata_memory_keep_shared`). So counts are plain. Set before the first
// task's thread starts and cleared after the last one is joined, so it
// never changes while another thread reads it.
static int threaded;
static int live_tasks;
#define THREADED __atomic_load_n(&threaded, __ATOMIC_RELAXED)

// With STRATA_MEMORY=check, freed objects are kept, filled with garbage and
// marked, so that touching one again stops the program instead of reading
// whatever reuses the memory.
static _Bool checking;
#define FREED INT64_MIN

// Whether counts must go through `strata_dup` / `strata_release`: in check
// mode. The compiled code reads it and otherwise updates counts itself
// (`strata.dup`, `strata.release` in the IR).
int32_t strata_slow_counts = 0;

void strata_memory_threaded(_Bool on);

static void set_threaded(int v) {
  __atomic_store_n(&threaded, v, __ATOMIC_RELAXED);
  __atomic_store_n(&strata_slow_counts, checking, __ATOMIC_RELAXED);
#ifdef STRATA_CORE_RT
  strata_memory_threaded(v);
#endif
}

// For code from a compiler that marked what crosses to a task shared, at a
// type it couldn't walk: never reached by the compiler's own code, which
// walks every type. Nothing to do.
void strata_share_unknown(void) {}

// The count word of an object.
static int64_t *count_of(void *p) { return (int64_t *)p - 1; }

// A frozen object's count word (core.rt's `frozen_mark`): reached by more
// than one thread, never counted again.
#define FROZEN (INT64_MIN | ((int64_t)1 << 40))

// A raw block (core.mem's `raw_alloc`): not counted, not cleared; out of
// memory ends the program, as for any allocation.
void *strata_raw_alloc(int64_t n) {
  void *p = malloc(n > 0 ? (size_t)n : 1);
  if (!p) {
    fputs("fault (Limit): out of memory\n", stderr);
    exit(101);
  }
  return p;
}

// An update in place that codegen proved finds its value held once
// (compiler/unique) found it shared: a mistake in the proof. Codegen calls
// this only where counts go through the runtime (in check mode, and while
// tasks run). In check mode it stops the program, naming the function and
// the statement `site`; else it returns.
void strata_proven_shared(Str *site) {
  if (!checking) return;
  fflush(stdout);
  fprintf(stderr, "memory: an update in place proven to find its value held once found it shared, in %.*s\n", (int)site->len, site->bytes);
  abort();
}

// Stops the program (core.mem's `raw_fail`): memory used wrongly.
_Noreturn void strata_raw_fail(Str *m) {
  fflush(stdout);
  fprintf(stderr, "%.*s\n", (int)m->len, m->bytes);
  abort();
}

// How many bytes a raw block holds (core.mem's `raw_size`).
int64_t strata_raw_size(void *p) { return (int64_t)usable_size(p); }

// A reserved range of addresses, zeroed, paged in as it is touched (core.mem's
// `raw_reserve`); NULL when the system refuses it.
void *strata_raw_reserve(int64_t n) {
#ifdef STRATA_WASM
  // (no address space to reserve: core.rt's small objects come from malloc)
  (void)n;
  return NULL;
#else
  void *r = n > 0 ? mmap(NULL, (size_t)n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0) : MAP_FAILED;
  return r == MAP_FAILED ? NULL : r;
#endif
}

// core.rt (core/rt.strata) replaces these when it is linked in
// (`STRATA_CORE_RT`); without it they are C.
#ifndef STRATA_CORE_RT
// In check mode, every object made (to list those still alive at the end).
static int64_t **made;
static int64_t nmade, capmade;

static _Noreturn void freed_again(const char *what) {
  fflush(stdout);
  fprintf(stderr, "memory: %s of a freed object\n", what);
  abort();
}

// Small objects (at most OBJECT_MAX bytes with their count word: mostly
// Options, tuples, records, list headers and short strings) come from free
// lists, one per size class in 16-byte steps. The lists are carved from 64 KB
// chunks of one reserved range of addresses. `strata_free` knows a small
// object by its address, and its class from `chunk_class`. This is much
// cheaper than malloc and free for objects made and dropped all the time.
// The lists are shared by all threads behind a spinlock: one atomic exchange
// when no other thread wants it. Bigger objects, and every object in check
// mode, come from malloc.
#define OBJECT_MAX 256
#define CLASSES (OBJECT_MAX / 16 + 1)
#define CHUNK ((size_t)1 << 16)
#define REGION ((size_t)1 << 34)
static char *region, *region_next;
static uint8_t chunk_class[REGION / CHUNK];
static void *free_list[CLASSES];
static int small_lock;

static void small_lock_take(void) {
  while (__atomic_exchange_n(&small_lock, 1, __ATOMIC_ACQUIRE))
    while (__atomic_load_n(&small_lock, __ATOMIC_RELAXED)) {}
}

static void small_lock_give(void) { __atomic_store_n(&small_lock, 0, __ATOMIC_RELEASE); }

static int in_region(void *c) { return region && (char *)c >= region && (char *)c < region + REGION; }

// A block of class `k` (16 * k bytes), or NULL when the region is used up
// or couldn't be reserved. The caller then uses malloc.
static int64_t *small_alloc(int k) {
  small_lock_take();
  void *b = free_list[k];
  if (!b) {
    if (!region) {
      void *r = mmap(NULL, REGION, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
      region_next = region = r == MAP_FAILED ? NULL : r;
    }
    if (!region || region_next + CHUNK > region + REGION) {
      small_lock_give();
      return NULL;
    }
    char *chunk = region_next;
    region_next += CHUNK;
    chunk_class[(size_t)(chunk - region) / CHUNK] = (uint8_t)k;
    size_t size = (size_t)k * 16;
    // the chunk's blocks, linked through their first word
    for (char *q = chunk + CHUNK - size - (CHUNK % size); q >= chunk; q -= size) {
      *(void **)q = b;
      b = q;
    }
  }
  free_list[k] = *(void **)b;
  small_lock_give();
  return b;
}

static void small_free(int64_t *c) {
  int k = chunk_class[(size_t)((char *)c - region) / CHUNK];
  small_lock_take();
  *(void **)c = free_list[k];
  free_list[k] = c;
  small_lock_give();
}

// A new object of `n` bytes, held once.
void *strata_alloc(int64_t n) {
  int64_t *c = NULL;
  if (!checking && n + 8 <= OBJECT_MAX) c = small_alloc((int)((n + 8 + 15) / 16));
  if (!c) c = malloc((size_t)n + 8);
  if (!c) {
    fputs("fault (Limit): out of memory\n", stderr);
    exit(101);
  }
  *c = 1;
  int th = THREADED;
  if (th) pthread_mutex_lock(&made_lock);
  allocated++;
  if (th) pthread_mutex_unlock(&made_lock);
  if (checking) {
    if (th) pthread_mutex_lock(&made_lock);
    if (nmade == capmade) made = realloc(made, (size_t)(capmade = capmade ? capmade * 2 : 1024) * sizeof *made);
    made[nmade++] = c;
    if (th) pthread_mutex_unlock(&made_lock);
  }
  return c + 1;
}

// One more holder of `p`.
void strata_dup(void *p) {
  int64_t *c = count_of(p);
  if (*c == FREED) freed_again("dup");
  else if (*c > 0) ++*c;
}

// One holder fewer: whether that was the last one, in which case the caller
// drops what the object holds and frees it.
_Bool strata_release(void *p) {
  int64_t *c = count_of(p);
  if (*c == FREED) freed_again("drop");
  return *c > 0 && --*c == 0;
}

// Frees an object whose contents are already dropped.
void strata_free(void *p) {
  int th = THREADED;
  if (th) pthread_mutex_lock(&made_lock);
  freed++;
  if (th) pthread_mutex_unlock(&made_lock);
  int64_t *c = count_of(p);
  if (in_region(c)) {
    small_free(c);
    return;
  }
  if (checking) {
    memset(p, 0xDB, usable_size(c) - 8);
    *c = FREED;
    return;
  }
  free(c);
}

// Whether `p` has a single holder, so it may be changed in place.
_Bool strata_unique(void *p) { return *count_of(p) == 1; }

// `strata_dup` / `strata_release` of `p` whose count word the compiled code
// read already (core.rt's take it, to read it once).
void strata_dup_word(void *p, int64_t v) {
  (void)v;
  strata_dup(p);
}

_Bool strata_release_word(void *p, int64_t v) {
  (void)v;
  return strata_release(p);
}

// Freezes `p` (code from a compiler that marked crossings shared): whether
// it wasn't frozen or a constant yet.
_Bool strata_share(void *p) {
  int64_t v = *count_of(p);
  if (v == 0 || v == FROZEN) return 0;
  *count_of(p) = FROZEN;
  return 1;
}
#else
void *strata_alloc(int64_t n);
void strata_dup(void *p);
_Bool strata_release(void *p);
void strata_free(void *p);
_Bool strata_unique(void *p);
_Bool strata_share(void *p);
// core.rt's tallies and the objects made in check mode (count words)
int64_t strata_memory_allocated(void);
int64_t strata_memory_freed(void);
int64_t *strata_memory_made(int64_t i);
void strata_memory_start(_Bool check);
void strata_memory_threaded(_Bool on);
void strata_memory_thread_end(void);
void strata_memory_spawning(void);
#endif

// A string has nothing in it to drop.
static void str_drop(void *s) {
  if (strata_release(s)) strata_free(s);
}

// With STRATA_MEMORY set, how many objects the program made and freed.
// In check mode, the first few still alive: their count, size and first
// word (a block's tag, a string's or a list's length), as text if it reads
// as a string.
static void memory_stats(void) {
#ifdef STRATA_CORE_RT
  int64_t allocated = strata_memory_allocated(), freed = strata_memory_freed();
#endif
  fprintf(stderr, "memory: %lld allocated, %lld freed, %lld live\n", (long long)allocated, (long long)freed, (long long)(allocated - freed));
  int shown = 0;
#ifdef STRATA_CORE_RT
  for (int64_t i = 0, *c; (c = strata_memory_made(i)) && shown < 20; i++) {
#else
  for (int64_t i = 0; i < nmade && shown < 20; i++) {
    int64_t *c = made[i];
#endif
    if (*c == FREED) continue;
    shown++;
    size_t size = usable_size(c) - 8;
    int64_t first = c[1];
    fprintf(stderr, "  live: count %lld, %zu bytes, first word %lld", (long long)*c, size, (long long)first);
    if (first >= 0 && (size_t)first + 8 <= size) {
      // as text, one line: anything but printable ASCII as `.`
      const unsigned char *t = (const unsigned char *)(c + 2);
      fputs(" \"", stderr);
      for (int64_t k = 0; k < first && k < 40; k++) fputc(t[k] >= 32 && t[k] < 127 ? t[k] : '.', stderr);
      fputc('"', stderr);
    }
    fputc('\n', stderr);
  }
}

static Str *str_alloc(int64_t len) {
  Str *s = strata_alloc((int64_t)sizeof(Str) + len);
  s->len = len;
  return s;
}

static Str *str_from(const char *c, int64_t len) {
  Str *s = str_alloc(len);
  memcpy(s->bytes, c, (size_t)len);
  return s;
}

static Str *str_c(const char *c) { return str_from(c, (int64_t)strlen(c)); }

#ifndef STRATA_CORE_RT
Str *strata_concat(Str *a, Str *b) {
  Str *s = str_alloc(a->len + b->len);
  memcpy(s->bytes, a->bytes, (size_t)a->len);
  memcpy(s->bytes + a->len, b->bytes, (size_t)b->len);
  return s;
}

// `a` then `b`, which the caller hands over (both are dropped).
Str *strata_concat_owned(Str *a, Str *b) {
  Str *s = strata_concat(a, b);
  str_drop(a);
  str_drop(b);
  return s;
}

_Bool strata_str_eq(Str *a, Str *b) { return a->len == b->len && memcmp(a->bytes, b->bytes, (size_t)a->len) == 0; }

int64_t strata_str_cmp(Str *a, Str *b) {
  int64_t n = a->len < b->len ? a->len : b->len;
  int c = memcmp(a->bytes, b->bytes, (size_t)n);
  if (c != 0) return c < 0 ? -1 : 1;
  return a->len < b->len ? -1 : a->len > b->len;
}

// Strings are indexed by character: the length counts code points.
int64_t strata_str_len(Str *s) {
  int64_t n = 0;
  for (int64_t i = 0; i < s->len; i++)
    if ((s->bytes[i] & 0xC0) != 0x80) n++;
  return n;
}
#else
// (core.rt's: the string functions, below too)
Str *strata_concat(Str *a, Str *b);
Str *strata_concat_owned(Str *a, Str *b);
int64_t strata_str_len(Str *s);
int64_t strata_str_cmp(Str *a, Str *b);
Str *strata_str_trim(Str *s);
#endif

// ---- faults ----

// The functions being run, outermost first, which a fault shows. A
// recursion is one run of the same function (`down (95846 times)`), so a
// deep one costs nothing to keep. Only the first FRAMES runs are kept.
#define FRAMES 4096
// The call stack (`runs` in use, counting those past FRAMES), and the
// state of the thread's run (a test, a fuzz case) and its faults. With
// core.rt linked in (`STRATA_CORE_RT`) these are core.fault's and
// core.test's `builtin thread static` blocks, laid out as these; without it,
// this file's own thread-locals.
typedef struct {
  int64_t runs;
  Str *frames[FRAMES];
  int64_t counts[FRAMES];
} CallStack;

typedef struct {
  int64_t started;              // (core.test's: 1 once `rng` and `test_seed` start at 7)
  uint64_t rng;                 // the generators' state
  uint64_t test_seed;           // where a test's numbers start
  sigjmp_buf *trap;             // where a fault goes back to (a test, a task)
  int64_t fault_kind;           // the last caught fault: its kind, message, stack
  Str *fault_msg;
  char *fault_stack;
  char *printed;                // what a test printed
  size_t printed_len, printed_cap;
  int64_t capturing;            // whether a test's output is kept
  int64_t steps, counting;      // a fuzz case's step budget
  char *fuzz_args;              // a fuzz case's arguments as code
  size_t fuzz_args_len;
  int64_t *given;               // values the host wrote for compiled code
  int64_t ct_kept;              // compile-time code's value
  int64_t trace_depth;          // `--trace`'s indentation
} RunState;

#ifdef STRATA_CORE_RT
CallStack *strata_call_stack(void);
RunState *strata_run_state(void);
#define CALLS (*strata_call_stack())
#define RS strata_run_state()
#else
static _Thread_local CallStack calls_c;
static _Thread_local RunState run_c = {1, 7, 7};
#define CALLS calls_c
#define RS (&run_c)
#endif

#ifndef STRATA_CORE_RT
void strata_enter(Str *name) {
  __typeof__(CALLS) *c = &CALLS;
  int64_t r = c->runs;
  if (r > 0 && r <= FRAMES && c->frames[r - 1] == name) {
    c->counts[r - 1]++;
    return;
  }
  if (r < FRAMES) {
    c->frames[r] = name;
    c->counts[r] = 1;
  }
  c->runs = r + 1;
}

void strata_leave(void) {
  __typeof__(CALLS) *c = &CALLS;
  int64_t r = c->runs;
  if (r <= FRAMES && --c->counts[r - 1] > 0) return;
  c->runs = r - 1;
}

// `--trace` (compiler/codegen's): each traced call and return on stderr,
// indented by depth, its values shown by the compiled code:
// `→ total([1, 2])`, then `← total: 3`.

void strata_trace_enter(Str *name, Str *args) {
  for (int64_t i = 0; i < RS->trace_depth; i++) fputs("  ", stderr);
  fprintf(stderr, "\xe2\x86\x92 %.*s(%.*s)\n", (int)name->len, name->bytes, (int)args->len, args->bytes);
  RS->trace_depth++;
}

void strata_trace_leave(Str *name, Str *value) {
  if (RS->trace_depth > 0) RS->trace_depth--;
  for (int64_t i = 0; i < RS->trace_depth; i++) fputs("  ", stderr);
  if (value)
    fprintf(stderr, "\xe2\x86\x90 %.*s: %.*s\n", (int)name->len, name->bytes, (int)value->len, value->bytes);
  else
    fprintf(stderr, "\xe2\x86\x90 %.*s\n", (int)name->len, name->bytes);
}

#ifndef STRATA_CORE_RT
#endif

// The call stack as `strata run` shows it, "" when empty. Four or more calls
// in a row of one function are one entry.
static char *stack_from(Str **frames, int64_t *counts, int64_t runs) {
  size_t n = 16;
  for (int64_t i = 0; i < runs && i < FRAMES; i++) n += ((size_t)frames[i]->len + 4) * (counts[i] < 4 ? (size_t)counts[i] : 1) + 32;
  char *t = malloc(n), *p = t;
  *p = 0;
  for (int64_t i = 0; i < runs && i < FRAMES; i++) {
    if (counts[i] >= 4) p += sprintf(p, "%s%.*s (%lld times)", i ? " -> " : "", (int)frames[i]->len, frames[i]->bytes, (long long)counts[i]);
    else
      for (int64_t k = 0; k < counts[i]; k++) p += sprintf(p, "%s%.*s", i || k ? " -> " : "", (int)frames[i]->len, frames[i]->bytes);
  }
  if (runs > FRAMES) strcpy(p, " -> ...");
  return t;
}
#else
// (core.fault's, through core.rt)
char *strata_stack_text(Str **frames, int64_t *counts, int64_t runs);
static char *stack_from(Str **frames, int64_t *counts, int64_t runs) { return strata_stack_text(frames, counts, runs); }
#endif

static char *stack_text(void) { return stack_from(CALLS.frames, CALLS.counts, CALLS.runs); }

static void print_stack(void) {
  if (CALLS.runs == 0) return;
  char *t = stack_text();
  fprintf(stderr, "    stack: %s\n", t);
  free(t);
}

#ifndef STRATA_WASM  // (not in a WebAssembly module: runtime/wasm.h)
// ---- tests ----
//
// `strata test` with the JIT calls each test's function through
// `strata_test`. A fault ends the test, coming back here instead of ending
// the process, and what the test prints is kept.

// A run's state is per thread: the JIT may run code on several threads at
// once (compile-time code in one, a test or fuzz case in another).
static void catch_overflow(void);

// ---- the scheduler: tasks as coroutines ----
//
// A task is a context: a stack of its own (reserved with a guard page below
// it, committed by the system as it is touched) and the runtime state that
// is per thread elsewhere. Contexts run on carriers: OS threads, each with
// a ready list, a kqueue and timers. A thread running Strata code (the
// program's, a test's) is a carrier, with its own code as its root context;
// more carriers start when the thread's own code spawns, up to
// STRATA_CARRIERS (default: the number of cores; 1 in a test). A task
// stays on the carrier it starts on: compiled code may keep a thread-local
// address across a call, and each thread has its own free lists.
//
// Every wait parks the running context (`park_now`), and the carrier runs
// its next ready one, or waits in kqueue for a descriptor, a timer or
// another thread's `unpark`. What wakes a context unparks it: a change to a
// channel it waits on, the end of a task it awaits, a timer, a descriptor
// ready, a helper thread's call done, a cancellation. A context waiting
// isn't woken by anything else.
//
// Locks: each carrier has its own (`Carrier.lock`: its ready list, timers,
// and its contexts' states), which passes from one context to the next with
// the switch. Each channel has its own, and each run (the program, a test)
// one for its tasks, scopes and waiters. A context waits holding the lock of
// what it waits on (`park`), which lets it go once the context is parked;
// a waker holds that lock too, so no wake is lost between the two. A wake
// that comes while the context still runs is kept (`permit`): its next park
// returns at once. The order is: channels (by address), then a run's, then a
// carrier's. A run counts its contexts not in a wait that can't end by
// itself (`Run.active`): the park that takes it to 0 looks for a stuck run.
//
// Time slices: a ticker thread looks at every carrier each 10 ms; one that
// has run the same context since the last look, and has something else to
// run, is asked to yield (`slice`, counted in `strata_cancel_any`). The
// compiled code reads that word at its cancellation points, loop back edges
// and function entries included, and yields in `strata_cancelled`.

#include <sys/mman.h>
#include <sys/ucontext.h>
#ifdef __APPLE__
#include <sys/event.h>
#elif defined(__linux__)
#include <sys/epoll.h>
#include <sys/eventfd.h>
#endif

struct Channel;
struct Contained;
struct Run;
struct Waiter;
struct TaskScope;
struct Task;
struct Carrier;

// std.net's per-task results: a call's status and message, the bytes read.
typedef struct NetState {
  int status;
  char msg[256];
  char *reply;
  uint8_t *bytes;
  size_t bytes_len, bytes_cap;
} NetState;

enum { CTX_RUNNING, CTX_READY, CTX_PARKED, CTX_DEAD };

typedef struct Context {
  void *sp;                    // saved by `strata_context_swap` while it doesn't run
  char *map;                   // its stack's mapping, guard page first (NULL: a thread's own stack)
  size_t map_size;
  int32_t state;
  struct Context *next_ready;
  struct Carrier *carrier;
  void (*entry)(void *);
  void *arg;
  struct Task *freeing;        // its task, freed with it (handle gone)
  // the runtime's state for the code it runs
  char *t_stack_lo, *t_stack_hi;
  struct Channel **t_held;
  int64_t t_nheld, t_capheld;
  struct Contained *t_contained;
  struct Run *t_my_run;
  struct Waiter *t_me;
  char *t_task_origin;
  struct TaskScope *t_open_scopes;
  struct Task *t_self_task;
  _Bool t_unwound;
  NetState *net;
  // core.rt's per-thread blocks, kept here while it doesn't run
  RunState rs;
  int64_t calls_runs, calls_cap;
  Str **calls_frames;
  int64_t *calls_counts;
  int64_t heap_arena, heap_site;
  // a timer or descriptor it waits on
  int64_t timer_at, timer_index;
  _Bool io_ready;
  _Bool permit;                // unparked while it ran: its next park returns at once
  int32_t woken;               // its wait was given a wake already (`wake_one`)
  int64_t *park_count;         // its run's `active`, while it is parked in a counted wait
} Context;

typedef struct Carrier {
  pthread_mutex_t lock;        // its ready list, timers, `dead`, and its contexts' states
  Context root;                // the thread's own code
  Context *ready_first, *ready_last;
  int64_t nready;
  Context *ready_next;          // readied by the context running here: runs next (`unpark`)
  int32_t next_streak;          // how many times in a row `ready_next` went first
  Context *dead;               // a context that ended, freed once the carrier is off its stack
  Context **timers;            // a heap by `timer_at`
  int64_t ntimers, captimers;
  int kq;                      // its kqueue, or its epoll descriptor on Linux
  int wake_fd;                 // Linux: the eventfd another thread writes to wake it
  int32_t sleeping;            // waiting in kqueue with nothing to run
  int32_t slice;               // the ticker asked the running context to yield
  _Bool worker;                // a thread of the scheduler's own
  _Bool own;                   // an `OwnThread` task's: runs that task only
  int32_t busy;                // running a context, not waiting for one
  CallStack *calls;            // its thread's call stack, for `--stalls`
  Context *running;            // the context it runs, for `--stalls`
  int64_t stall_since;         // when the ticker's yield request still pending began (0: none)
  int32_t stall_looks;         // looks since then with no switch
  char stall_where[512];       // the call stack seen during the stall
  int64_t tasks;               // tasks living on it
  int64_t io_waits;            // contexts waiting for a descriptor
  uint64_t polls;              // switches since it last looked at its kqueue, mod 64
  uint64_t switches, seen;     // for the ticker
  int64_t next_deadline;       // its first timer's, for the ticker (INT64_MAX: none)
  int64_t *heap;               // core.rt's `heap` block of this thread
  _Bool seeded;                // a test's: the next ready context is chosen by `rng`
  uint64_t rng;
  uint64_t schedule_seed;       // where `rng` started: STRATA_SCHEDULE_SEED replays the order
  struct Carrier *next_all;
} Carrier;

static pthread_mutex_t carriers_lock = PTHREAD_MUTEX_INITIALIZER;
static Carrier *all_carriers;  // under `carriers_lock`
static _Thread_local Context *cur_context;
int32_t strata_cancel_any = 0;

// Cancellations pending (tasks told to stop, runs that panicked) and
// carriers asked to yield. While it is 0, compiled code doesn't look
// further (codegen's cancel points).

static Context *thread_root(void);
static inline Context *cur_ctx(void) {
  Context *c = cur_context;
  return c ? c : thread_root();
}
#define CUR (cur_ctx())
#define held (CUR->t_held)
#define nheld (CUR->t_nheld)
#define capheld (CUR->t_capheld)
#define contained (CUR->t_contained)
#define my_run (CUR->t_my_run)
#define me (CUR->t_me)
#define task_origin (CUR->t_task_origin)
#define open_scopes (CUR->t_open_scopes)
#define self_task (CUR->t_self_task)
#define unwound (CUR->t_unwound)
#define stack_lo (CUR->t_stack_lo)
#define stack_hi (CUR->t_stack_hi)

static int64_t mono_ns(void);
_Noreturn void strata_fault(int32_t kind, Str *msg);

#ifdef STRATA_CORE_RT
int64_t *strata_heap_words(void);
#endif

// The switch: saves the callee-saved registers on this stack and its
// pointer in `*save`, then loads the other context's (arm64).
void strata_context_swap(void **save, void *load);
void strata_context_start(void);
void strata_context_entry(Context *c);
#if defined(__aarch64__)
#ifdef __APPLE__
#define CTX_SYM(x) "_" #x
#else
#define CTX_SYM(x) #x
#endif
__asm__(".text\n"
        ".p2align 2\n"
        ".globl " CTX_SYM(strata_context_swap) "\n" CTX_SYM(strata_context_swap) ":\n"
        "  sub sp, sp, #160\n"
        "  stp x19, x20, [sp, #0]\n"
        "  stp x21, x22, [sp, #16]\n"
        "  stp x23, x24, [sp, #32]\n"
        "  stp x25, x26, [sp, #48]\n"
        "  stp x27, x28, [sp, #64]\n"
        "  stp x29, x30, [sp, #80]\n"
        "  stp d8, d9, [sp, #96]\n"
        "  stp d10, d11, [sp, #112]\n"
        "  stp d12, d13, [sp, #128]\n"
        "  stp d14, d15, [sp, #144]\n"
        "  mov x9, sp\n"
        "  str x9, [x0]\n"
        "  mov sp, x1\n"
        "  ldp x19, x20, [sp, #0]\n"
        "  ldp x21, x22, [sp, #16]\n"
        "  ldp x23, x24, [sp, #32]\n"
        "  ldp x25, x26, [sp, #48]\n"
        "  ldp x27, x28, [sp, #64]\n"
        "  ldp x29, x30, [sp, #80]\n"
        "  ldp d8, d9, [sp, #96]\n"
        "  ldp d10, d11, [sp, #112]\n"
        "  ldp d12, d13, [sp, #128]\n"
        "  ldp d14, d15, [sp, #144]\n"
        "  add sp, sp, #160\n"
        "  ret\n"
        ".p2align 2\n"
        ".globl " CTX_SYM(strata_context_start) "\n" CTX_SYM(strata_context_start) ":\n"
        "  mov x0, x19\n"
        "  mov x29, #0\n"
        "  bl " CTX_SYM(strata_context_entry) "\n"
        "  brk #1\n");
#elif defined(__x86_64__)
#ifdef __APPLE__
#define CTX_SYM(x) "_" #x
#else
#define CTX_SYM(x) #x
#endif
// The callee-saved registers of the System V convention: rbx, rbp, r12-r15
// (and the return address the call pushed). The frame a new context starts
// from (`new_context`) holds them in the same order, rbx being the context.
__asm__(".text\n"
        ".p2align 4\n"
        ".globl " CTX_SYM(strata_context_swap) "\n" CTX_SYM(strata_context_swap) ":\n"
        "  pushq %rbp\n"
        "  pushq %rbx\n"
        "  pushq %r12\n"
        "  pushq %r13\n"
        "  pushq %r14\n"
        "  pushq %r15\n"
        "  subq $8, %rsp\n"
        "  stmxcsr (%rsp)\n"
        "  fnstcw 4(%rsp)\n"
        "  movq %rsp, (%rdi)\n"
        "  movq %rsi, %rsp\n"
        "  ldmxcsr (%rsp)\n"
        "  fldcw 4(%rsp)\n"
        "  addq $8, %rsp\n"
        "  popq %r15\n"
        "  popq %r14\n"
        "  popq %r13\n"
        "  popq %r12\n"
        "  popq %rbx\n"
        "  popq %rbp\n"
        "  ret\n"
        ".p2align 4\n"
        ".globl " CTX_SYM(strata_context_start) "\n" CTX_SYM(strata_context_start) ":\n"
        "  movq %rbx, %rdi\n"
        "  xorl %ebp, %ebp\n"
        "  pushq $0\n"
        "  jmp " CTX_SYM(strata_context_entry) "\n");
#else
#error "green tasks need an arm64 or x86-64 context switch"
#endif

// The program's `task_stack` (`[run]` in strata.toml), in bytes, when it
// sets one: `strata build` adds a definition to the program, in place of
// this one.
__attribute__((weak)) int64_t strata_task_stack_default = 0;

// The stack a task gets: STRATA_TASK_STACK_KB, else the program's
// `task_stack`, else 8 MB, reserved; only the pages it touches take memory.
static size_t task_stack_size(void) {
  static size_t size;
  if (!size) {
    const char *e = getenv("STRATA_TASK_STACK_KB");
    int64_t program = strata_task_stack_default;
    size_t s = e && atol(e) > 0 ? (size_t)atol(e) * 1024 : program > 0 ? (size_t)program : (size_t)8 << 20;
    size_t page = (size_t)getpagesize();
    size = (s + page - 1) / page * page;
  }
  return size;
}

// The stack the next task this thread starts asks for (`spawn(stack: n)`),
// in bytes; 0 for the program's.
static _Thread_local size_t next_task_stack;

void strata_next_task_stack(int64_t bytes) {
  next_task_stack = bytes > 0 ? (size_t)bytes : 0;
}

// Stacks of ended tasks, kept for the next ones: each thread's own.
#define STACKS_KEPT 256
static _Thread_local char *kept_stacks[STACKS_KEPT];
static _Thread_local int nkept_stacks;

static Context *new_context(Carrier *k, void (*entry)(void *), void *arg) {
  Context *c = calloc(1, sizeof *c);
  if (!c) strata_fault(6, str_c("out of memory"));
  size_t page = (size_t)getpagesize(), size = task_stack_size();
  _Bool own_size = next_task_stack != 0;
  if (own_size) size = (next_task_stack + page - 1) / page * page;
  next_task_stack = 0;
  c->map_size = size + page;
  c->map = nkept_stacks && !own_size ? kept_stacks[--nkept_stacks] : NULL;
  if (!c->map) {
    c->map = mmap(NULL, c->map_size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (c->map == MAP_FAILED) strata_fault(6, str_c("out of memory (no stack for a task)"));
    mprotect(c->map, page, PROT_NONE);
  }
  c->t_stack_lo = c->map + page;
  c->t_stack_hi = c->map + c->map_size;
  uint64_t *frame = (uint64_t *)(void *)(c->t_stack_hi - 160);
  memset(frame, 0, 160);
#if defined(__x86_64__)
  // (the control words, r15-r12, rbx: the context, rbp, the return address)
  frame[0] = 0x1F80 | ((uint64_t)0x037F << 32);
  frame[5] = (uint64_t)(uintptr_t)c;
  frame[7] = (uint64_t)(uintptr_t)strata_context_start;
#else
  frame[0] = (uint64_t)(uintptr_t)c;
  frame[11] = (uint64_t)(uintptr_t)strata_context_start;
#endif
  c->sp = frame;
  c->carrier = k;
  c->entry = entry;
  c->arg = arg;
  c->timer_index = -1;
  c->state = CTX_PARKED;
  return c;
}

static void free_task(struct Task *t);

// (on its carrier, holding the carrier's lock)
static void free_context(Context *c) {
  if (nkept_stacks < STACKS_KEPT && c->map_size == task_stack_size() + (size_t)getpagesize()) kept_stacks[nkept_stacks++] = c->map;
  else munmap(c->map, c->map_size);
  free(c->calls_frames);
  free(c->calls_counts);
  if (c->net) {
    free(c->net->reply);
    free(c->net->bytes);
    free(c->net);
  }
  free(c->t_held);
  free(c);
}

static void save_state(Context *c) {
  memcpy(&c->rs, RS, sizeof(RunState));
  __typeof__(CALLS) *cs = &CALLS;
  int64_t n = cs->runs < FRAMES ? cs->runs : FRAMES;
  if (n > c->calls_cap) {
    c->calls_cap = n < 16 ? 16 : n * 2;
    if (c->calls_cap > FRAMES) c->calls_cap = FRAMES;
    c->calls_frames = realloc(c->calls_frames, (size_t)c->calls_cap * sizeof(Str *));
    c->calls_counts = realloc(c->calls_counts, (size_t)c->calls_cap * sizeof(int64_t));
  }
  if (n > 0) {
    memcpy(c->calls_frames, cs->frames, (size_t)n * sizeof(Str *));
    memcpy(c->calls_counts, cs->counts, (size_t)n * sizeof(int64_t));
  }
  c->calls_runs = cs->runs;
  Carrier *k = c->carrier;
  if (k->heap) {
    c->heap_arena = k->heap[37];
    c->heap_site = k->heap[39];
  }
}

static void load_state(Context *c) {
  memcpy(RS, &c->rs, sizeof(RunState));
  __typeof__(CALLS) *cs = &CALLS;
  int64_t n = c->calls_runs < FRAMES ? c->calls_runs : FRAMES;
  if (n > 0) {
    memcpy(cs->frames, c->calls_frames, (size_t)n * sizeof(Str *));
    memcpy(cs->counts, c->calls_counts, (size_t)n * sizeof(int64_t));
  }
  cs->runs = c->calls_runs;
  Carrier *k = c->carrier;
  if (k->heap) {
    k->heap[37] = c->heap_arena;
    k->heap[39] = c->heap_site;
  }
}

static void wake_carrier(Carrier *k) {
#ifdef __APPLE__
  struct kevent e;
  EV_SET(&e, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
  kevent(k->kq, &e, 1, NULL, 0, NULL);
#elif defined(__linux__)
  uint64_t one = 1;
  ssize_t w = write(k->wake_fd, &one, sizeof one);
  (void)w;
#endif
}

static void init_carrier(Carrier *k) {
  pthread_mutex_init(&k->lock, NULL);
  k->root.carrier = k;
  k->root.state = CTX_RUNNING;
  k->root.timer_index = -1;
  k->next_deadline = INT64_MAX;
#ifdef __APPLE__
  k->kq = kqueue();
  struct kevent e;
  EV_SET(&e, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
  kevent(k->kq, &e, 1, NULL, 0, NULL);
#elif defined(__linux__)
  k->kq = epoll_create1(EPOLL_CLOEXEC);
  k->wake_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
  struct epoll_event e = {.events = EPOLLIN, .data.ptr = NULL};
  epoll_ctl(k->kq, EPOLL_CTL_ADD, k->wake_fd, &e);
#endif
  pthread_mutex_lock(&carriers_lock);
  k->next_all = all_carriers;
  all_carriers = k;
  pthread_mutex_unlock(&carriers_lock);
}

// This thread's own context, made at its first use.
static Context *thread_root(void) {
  Carrier *k = calloc(1, sizeof *k);
  if (!k) abort();
  init_carrier(k);
  k->busy = 1;
  k->calls = &CALLS;
#ifdef STRATA_CORE_RT
  k->heap = strata_heap_words();
#endif
  cur_context = &k->root;
  return cur_context;
}

static void push_ready(Carrier *k, Context *c) {
  c->next_ready = NULL;
  if (k->ready_last) k->ready_last->next_ready = c;
  else k->ready_first = c;
  k->ready_last = c;
  k->nready++;
}

// The next context to run: the first ready one, or in a test one chosen by
// the test's numbers, so a seed replays an order.
static Context *pop_ready(Carrier *k) {
  Context *n = k->ready_next;
  if (n && (k->next_streak < 16 || !k->ready_first)) {
    k->ready_next = NULL;
    k->next_streak++;
    k->nready--;
    return n;
  }
  if (n) {
    k->ready_next = NULL;
    k->nready--;
    push_ready(k, n);
  }
  k->next_streak = 0;
  if (!k->ready_first) return NULL;
  Context **at = &k->ready_first, *prev = NULL;
  if (k->seeded && k->nready > 1) {
    k->rng = k->rng * 6364136223846793005ULL + 1442695040888963407ULL;
    int64_t i = (int64_t)((k->rng >> 33) % (uint64_t)k->nready);
    while (i-- > 0) {
      prev = *at;
      at = &(*at)->next_ready;
    }
  }
  Context *c = *at;
  *at = c->next_ready;
  if (k->ready_last == c) k->ready_last = prev;
  k->nready--;
  c->next_ready = NULL;
  return c;
}

static void waiter_woken(Context *c);

// Makes a parked context ready (holding its carrier's lock); a running one
// keeps the wake for its next park.
static void unpark_held(Context *c) {
  if (c->state != CTX_PARKED) {
    if (c->state == CTX_RUNNING) c->permit = 1;
    return;
  }
  c->state = CTX_READY;
  if (c->park_count) {
    __atomic_add_fetch(c->park_count, 1, __ATOMIC_ACQ_REL);
    c->park_count = NULL;
  }
  waiter_woken(c);
  Carrier *k = c->carrier;
  if (cur_context && cur_context->carrier == k && !k->seeded) {
    // a context readied here runs next: an answer comes before the others' turns
    if (k->ready_next) {
      k->nready--;
      push_ready(k, k->ready_next);
    }
    k->ready_next = c;
    k->nready++;
  } else {
    push_ready(k, c);
  }
  if (__atomic_load_n(&k->sleeping, __ATOMIC_RELAXED)) wake_carrier(k);
}

static void unpark(Context *c) {
  Carrier *k = c->carrier;
  pthread_mutex_lock(&k->lock);
  unpark_held(c);
  pthread_mutex_unlock(&k->lock);
}

// ---- timers: a heap per carrier, by deadline ----

static void timer_swap(Carrier *k, int64_t i, int64_t j) {
  Context *a = k->timers[i];
  k->timers[i] = k->timers[j];
  k->timers[j] = a;
  k->timers[i]->timer_index = i;
  k->timers[j]->timer_index = j;
}

static void timer_up(Carrier *k, int64_t i) {
  while (i > 0 && k->timers[(i - 1) / 2]->timer_at > k->timers[i]->timer_at) {
    timer_swap(k, i, (i - 1) / 2);
    i = (i - 1) / 2;
  }
}

static void timer_down(Carrier *k, int64_t i) {
  for (;;) {
    int64_t l = 2 * i + 1, r = l + 1, m = i;
    if (l < k->ntimers && k->timers[l]->timer_at < k->timers[m]->timer_at) m = l;
    if (r < k->ntimers && k->timers[r]->timer_at < k->timers[m]->timer_at) m = r;
    if (m == i) return;
    timer_swap(k, i, m);
    i = m;
  }
}

static void timer_add(Carrier *k, Context *c, int64_t at) {
  if (k->ntimers == k->captimers) k->timers = realloc(k->timers, (size_t)(k->captimers = k->captimers ? k->captimers * 2 : 16) * sizeof *k->timers);
  c->timer_at = at;
  c->timer_index = k->ntimers;
  k->timers[k->ntimers++] = c;
  timer_up(k, c->timer_index);
  __atomic_store_n(&k->next_deadline, k->timers[0]->timer_at, __ATOMIC_RELAXED);
}

static void timer_remove(Carrier *k, Context *c) {
  int64_t i = c->timer_index;
  if (i < 0) return;
  c->timer_index = -1;
  k->ntimers--;
  if (i < k->ntimers) {
    k->timers[i] = k->timers[k->ntimers];
    k->timers[i]->timer_index = i;
    timer_up(k, i);
    timer_down(k, k->timers[i]->timer_index);
  }
  __atomic_store_n(&k->next_deadline, k->ntimers ? k->timers[0]->timer_at : INT64_MAX, __ATOMIC_RELAXED);
}

static void fire_timers(Carrier *k, int64_t now) {
  while (k->ntimers && k->timers[0]->timer_at <= now) {
    Context *c = k->timers[0];
    timer_remove(k, c);
    unpark_held(c);
  }
}

// What is ready on this carrier's kqueue and timers (holding its lock, let
// go meanwhile): waits for it when `block` and nothing is ready.
static void poll_carrier(Carrier *k, _Bool block) {
  fire_timers(k, mono_ns());
  if (block && k->nready) return;
  if (!block && !k->io_waits) return;
#ifdef __APPLE__
  struct timespec ts = {0, 0}, *tp = &ts;
  if (block) {
    if (k->ntimers) {
      int64_t d = k->timers[0]->timer_at - mono_ns();
      if (d < 0) d = 0;
      ts.tv_sec = d / 1000000000;
      ts.tv_nsec = d % 1000000000;
    } else {
      tp = NULL;
    }
    __atomic_store_n(&k->sleeping, 1, __ATOMIC_RELAXED);
    __atomic_store_n(&k->busy, 0, __ATOMIC_RELAXED);
  }
  pthread_mutex_unlock(&k->lock);
  struct kevent ev[64];
  int n = kevent(k->kq, NULL, 0, ev, 64, tp);
  pthread_mutex_lock(&k->lock);
  __atomic_store_n(&k->sleeping, 0, __ATOMIC_RELAXED);
  for (int i = 0; i < n; i++)
    if (ev[i].filter == EVFILT_READ || ev[i].filter == EVFILT_WRITE) {
      Context *w = ev[i].udata;
      w->io_ready = 1;
      unpark_held(w);
    }
#elif defined(__linux__)
  int timeout = 0;
  if (block) {
    if (k->ntimers) {
      int64_t d = k->timers[0]->timer_at - mono_ns();
      timeout = d <= 0 ? 0 : (int)((d + 999999) / 1000000);
    } else {
      timeout = -1;
    }
    __atomic_store_n(&k->sleeping, 1, __ATOMIC_RELAXED);
    __atomic_store_n(&k->busy, 0, __ATOMIC_RELAXED);
  }
  pthread_mutex_unlock(&k->lock);
  struct epoll_event ev[64];
  int n = epoll_wait(k->kq, ev, 64, timeout);
  pthread_mutex_lock(&k->lock);
  __atomic_store_n(&k->sleeping, 0, __ATOMIC_RELAXED);
  for (int i = 0; i < n; i++) {
    Context *w = ev[i].data.ptr;
    if (!w) {
      uint64_t count;
      ssize_t r = read(k->wake_fd, &count, sizeof count);
      (void)r;
      continue;
    }
    w->io_ready = 1;
    unpark_held(w);
  }
#endif
  fire_timers(k, mono_ns());
}

// Runs the carrier's next ready context, `c` itself included, waiting for
// one if none is (holding the carrier's lock, which passes to it). Returns once
// `c` runs again; never for a dead one.
static void after_switch(void);
static void run_next(Carrier *k, Context *c) {
  for (;;) {
    // a carrier that always has something to run still looks for input now and then
    if (k->io_waits && (++k->polls & 63) == 0) poll_carrier(k, 0);
    Context *n = pop_ready(k);
    if (n) {
      n->state = CTX_RUNNING;
      __atomic_store_n(&k->busy, !(k->worker && n == &k->root), __ATOMIC_RELAXED);
      __atomic_store_n(&k->running, n, __ATOMIC_RELEASE);
      if (n == c) return;
      __atomic_add_fetch(&k->switches, 1, __ATOMIC_RELAXED);
      load_state(n);
      cur_context = n;
      strata_context_swap(&c->sp, n->sp);
      after_switch();
      return;
    }
    poll_carrier(k, 1);
  }
}

// The context that ended before this one ran: its stack is free now.
static void after_switch(void) {
  Carrier *k = cur_context->carrier;
  Context *d = k->dead;
  if (d && d != cur_context) {
    k->dead = NULL;
    free_context(d);
  }
}

static void waiter_parked(Context *c);
static int64_t *counted_wait(Context *c);
static _Bool stuck_at_park(Context *c);

// Parks the running context until something unparks it, or until `at`
// (monotonic; 0: no deadline). `locks` (held: what it waits on) are let go
// once it is parked and taken again before this returns. A wake that came
// while it ran makes this return at once. The run's last context to start a
// counted wait looks for a stuck run instead (`stuck_at_park`): when it was
// stuck, this returns without waiting, for the caller to look again.
static void park(pthread_mutex_t **locks, int nlocks, int64_t at) {
  Context *c = CUR;
  Carrier *k = c->carrier;
  // (a wait that stays in its queues, as a `select`'s, can be chosen again)
  __atomic_store_n(&c->woken, 0, __ATOMIC_RELAXED);
  pthread_mutex_lock(&k->lock);
  for (;;) {
    if (c->permit) {
      c->permit = 0;
      pthread_mutex_unlock(&k->lock);
      return;
    }
    int64_t *active = at ? NULL : counted_wait(c);
    if (active && __atomic_sub_fetch(active, 1, __ATOMIC_ACQ_REL) == 0) {
      __atomic_add_fetch(active, 1, __ATOMIC_ACQ_REL);
      pthread_mutex_unlock(&k->lock);
      if (stuck_at_park(c)) return;
      pthread_mutex_lock(&k->lock);
      continue;
    }
    c->park_count = active;
    break;
  }
  c->state = CTX_PARKED;
  if (at) timer_add(k, c, at);
  save_state(c);
  waiter_parked(c);
  for (int i = nlocks; i-- > 0;) pthread_mutex_unlock(locks[i]);
  run_next(k, c);
  if (at) timer_remove(k, c);
  pthread_mutex_unlock(&k->lock);
  for (int i = 0; i < nlocks; i++) pthread_mutex_lock(locks[i]);
}

static void park_on(pthread_mutex_t *lock) { park(&lock, 1, 0); }

// A task's code starts here, on its own stack, holding its carrier's lock.
void strata_context_entry(Context *c) {
  after_switch();
  pthread_mutex_unlock(&c->carrier->lock);
  c->entry(c->arg);
  abort();
}

// The running task's context ends: the carrier goes on with its others and
// frees it.
static _Noreturn void context_exit(void) {
  Context *c = CUR;
  Carrier *k = c->carrier;
  pthread_mutex_lock(&k->lock);
  c->state = CTX_DEAD;
  if (k->dead) free_context(k->dead);
  k->dead = c;
  if (k->own && __atomic_load_n(&k->tasks, __ATOMIC_RELAXED) == 0) unpark_held(&k->root);
  run_next(k, c);
  abort();
}

// ---- carriers of the scheduler's own ----

static int carriers_wanted(void) {
  static int n;
  if (!n) {
    const char *e = getenv("STRATA_CARRIERS");
    long v = e ? atol(e) : sysconf(_SC_NPROCESSORS_ONLN);
    n = v < 1 ? 1 : v > 64 ? 64 : (int)v;
  }
  return n;
}

static void catch_overflow(void);

static void *carrier_main(void *arg) {
  Carrier *k = arg;
  cur_context = &k->root;
  k->calls = &CALLS;
  catch_overflow();
#ifdef STRATA_CORE_RT
  k->heap = strata_heap_words();
#endif
  pthread_mutex_lock(&k->lock);
  for (;;) {
    k->root.state = CTX_PARKED;
    run_next(k, &k->root);
    if (k->own && __atomic_load_n(&k->tasks, __ATOMIC_RELAXED) == 0) break;
  }
  // an `OwnThread` carrier ends with its task; its record stays, out of the ticker's list
  pthread_mutex_unlock(&k->lock);
  pthread_mutex_lock(&carriers_lock);
  for (Carrier **at = &all_carriers; *at; at = &(*at)->next_all)
    if (*at == k) {
      *at = k->next_all;
      break;
    }
  pthread_mutex_unlock(&carriers_lock);
  close(k->kq);
  return NULL;
}

static Carrier *workers[64];
static int nworkers;
static uint64_t next_carrier;
static Carrier *first_carrier;  // carrier 0: the first thread's own that placed a task

// Where the next task this thread starts runs (`spawn(on: p)`), as
// core.task's `placement_code` gives it: `Carrier(i)` is `i`.
enum { PLACE_ANYWHERE = -1, PLACE_HERE = -2, PLACE_OWN_THREAD = -3, PLACE_DEFAULT = -100 };
static _Thread_local int64_t next_task_place = PLACE_DEFAULT;

// Where the next task this thread starts runs, as a code: `Carrier(i)` is
// `i`, `Anywhere` -1, `Here` -2, `OwnThread` -3 (for C code).
void strata_next_task_place(int64_t code) { next_task_place = code; }

// A `Placement` value (its tag, then `Carrier`'s index), given the tags of
// `Here`, `OwnThread` and `Carrier`; any other is `Anywhere`.
void strata_next_task_placement(const int64_t *place, int64_t here, int64_t own, int64_t carrier) {
  int64_t tag = place[0];
  next_task_place = tag == here ? PLACE_HERE : tag == own ? PLACE_OWN_THREAD : tag == carrier ? (int64_t)(uint32_t)place[1] : PLACE_ANYWHERE;
}

// The default placement: STRATA_PLACEMENT=spread is trial 8's rule (a
// thread's own spawns spread over the carriers in turn, a task's stay on
// its carrier); anything else is `Anywhere`.
static _Bool spread_rule(void) {
  static int v = -1;
  if (v < 0) {
    const char *e = getenv("STRATA_PLACEMENT");
    v = e && !strcmp(e, "spread");
  }
  return v;
}

// `Anywhere`'s load of a carrier: every task living on it, parked ones
// included (a connection waiting for its next request still lands on its
// carrier later); STRATA_ANYWHERE_BY=ready counts its ready tasks and the
// one it runs instead, as SPEC.md section 9.9 first wrote it.
static _Bool load_by_tasks(void) {
  static int v = -1;
  if (v < 0) {
    const char *e = getenv("STRATA_ANYWHERE_BY");
    v = !(e && !strcmp(e, "ready"));
  }
  return v;
}

static int64_t carrier_load(Carrier *k) {
  if (load_by_tasks()) return __atomic_load_n(&k->tasks, __ATOMIC_RELAXED) + (k->worker ? 0 : 1);
  return __atomic_load_n(&k->nready, __ATOMIC_RELAXED) + __atomic_load_n(&k->busy, __ATOMIC_RELAXED);
}

static void *carrier_main(void *arg);

static Carrier *start_carrier(_Bool own) {
  Carrier *w = calloc(1, sizeof *w);
  if (!w) return NULL;
  init_carrier(w);
  w->worker = 1;
  w->own = own;
  pthread_attr_t a;
  pthread_attr_init(&a);
  pthread_attr_setstacksize(&a, (size_t)1 << 20);
  pthread_t th;
  int failed = pthread_create(&th, &a, carrier_main, w);
  pthread_attr_destroy(&a);
  if (failed) return NULL;
  pthread_detach(th);
  return w;
}

// Carrier `i` (0 < i < carriers_wanted()): started at its first use.
static Carrier *worker_at(int i, Carrier *fallback) {
  pthread_mutex_lock(&carriers_lock);
  while (nworkers < i) {
    pthread_mutex_unlock(&carriers_lock);
    Carrier *w = start_carrier(0);
    if (!w) return fallback;
    pthread_mutex_lock(&carriers_lock);
    workers[nworkers] = w;
    __atomic_store_n(&nworkers, nworkers + 1, __ATOMIC_RELEASE);
  }
  Carrier *w = workers[i - 1];
  pthread_mutex_unlock(&carriers_lock);
  return w;
}

static Carrier *carrier_at(int i, Carrier *k) {
  if (i == 0) return first_carrier ? first_carrier : k;
  return worker_at(i, k);
}

// The carrier with the least load, the spawner's own on a tie; one not
// started yet has none.
static Carrier *least_loaded(Carrier *k, int n) {
  Carrier *best = k->own ? NULL : k;
  int64_t best_load = best ? carrier_load(k) : INT64_MAX;
  int best_index = -1;
  int started = __atomic_load_n(&nworkers, __ATOMIC_ACQUIRE);
  for (int i = 0; i < n; i++) {
    Carrier *c = i == 0 ? first_carrier : i <= started ? workers[i - 1] : NULL;
    if (c == k && best) continue;
    int64_t load = c ? carrier_load(c) : 0;
    if (load < best_load) {
      best_load = load;
      best = c;
      best_index = i;
      if (load == 0) break;
    }
  }
  if (!best) return carrier_at(best_index < 0 ? 0 : best_index, k);
  return best;
}

// STRATA_PLACEMENT_STATS=1: how tasks were placed, shown at the end:
// spawned by a thread's own code or by a task, and whether each went to
// the spawner's carrier.
static int64_t placed_counts[2][2];
static Carrier *placed_on[64];
static int64_t placed_there[64];

static void report_placements(void) {
  fprintf(stderr, "placements: from a thread's code %lld (%lld on its carrier), from a task %lld (%lld on its carrier); a thread's, by carrier:",
          (long long)(placed_counts[0][0] + placed_counts[0][1]), (long long)placed_counts[0][1],
          (long long)(placed_counts[1][0] + placed_counts[1][1]), (long long)placed_counts[1][1]);
  for (int i = 0; i < 64 && placed_on[i]; i++) fprintf(stderr, " %lld", (long long)placed_there[i]);
  fprintf(stderr, "\n");
}

static void count_placed(Carrier *k) {
  for (int i = 0; i < 64; i++) {
    Carrier *was = __atomic_load_n(&placed_on[i], __ATOMIC_ACQUIRE);
    if (!was) {
      Carrier *none = NULL;
      if (!__atomic_compare_exchange_n(&placed_on[i], &none, k, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) was = none;
      else was = k;
    }
    if (was == k) {
      __atomic_add_fetch(&placed_there[i], 1, __ATOMIC_RELAXED);
      return;
    }
  }
}

static void report_placements_and_end(int sig) {
  (void)sig;
  report_placements();
  _exit(0);
}

static Carrier *choose_carrier(void);

static Carrier *place_task(void) {
  static int stats = -1;
  if (stats < 0) {
    const char *e = getenv("STRATA_PLACEMENT_STATS");
    stats = e && *e && strcmp(e, "0");
    if (stats) {
      atexit(report_placements);
      signal(SIGTERM, report_placements_and_end);
    }
  }
  Carrier *from = CUR->carrier;
  _Bool in_task = CUR->t_self_task != NULL;
  Carrier *to = choose_carrier();
  if (stats) {
    __atomic_add_fetch(&placed_counts[in_task][to == from], 1, __ATOMIC_RELAXED);
    if (!in_task) count_placed(to);
  }
  return to;
}

// The carrier a new task runs on, by the placement asked for (section 9.9
// of SPEC.md). In a test, every task runs on the test's one carrier.
static Carrier *choose_carrier(void) {
  Context *c = CUR;
  Carrier *k = c->carrier;
  int64_t place = next_task_place;
  next_task_place = PLACE_DEFAULT;
  if (k->seeded) return k;
  if (!k->worker && !first_carrier) {
    pthread_mutex_lock(&carriers_lock);
    if (!first_carrier) first_carrier = k;
    pthread_mutex_unlock(&carriers_lock);
  }
  if (place == PLACE_OWN_THREAD) {
    Carrier *w = start_carrier(1);
    return w ? w : k;
  }
  int n = carriers_wanted();
  if (place == PLACE_DEFAULT) {
    if (!spread_rule()) place = PLACE_ANYWHERE;
    else {
      if (n <= 1 || ((c->t_self_task || c->t_contained || k->worker) && !k->own)) return k;
      int i = (int)(next_carrier++ % (uint64_t)n);
      return carrier_at(i, k);
    }
  }
  if (place == PLACE_HERE) return k->own ? least_loaded(k, n) : k;
  if (place >= 0) return carrier_at((int)(place % n), k);
  if (n <= 1) return k->own ? carrier_at(0, k) : k;
  return least_loaded(k, n);
}

// The number of carriers: 1 in a test.
int64_t strata_carriers(void) {
  Context *c = cur_context;
  if (c && c->carrier->seeded) return 1;
  return carriers_wanted();
}

// ---- time slices ----

// `strata run --stalls` (STRATA_STALLS=1): each call that held its carrier
// past a time slice, by where it was. A stall is the time from the
// ticker's request to yield to the first switch after it, seen at each
// look (10 ms apart).
typedef struct Stall {
  char where[512];
  int64_t count, total_ns, most_ns;
} Stall;

static Stall *stalls;
static int64_t nstalls, capstalls;
static pthread_mutex_t stalls_lock = PTHREAD_MUTEX_INITIALIZER;

static void report_stalls(void);

// (read at each look: `strata run --stalls` sets it after the compiler's
// own tasks started the ticker)
static _Bool stalls_on(void) {
  static int32_t on;
  if (on) return 1;
  const char *e = getenv("STRATA_STALLS");
  if (!(e && *e && strcmp(e, "0"))) return 0;
  if (!__atomic_exchange_n(&on, 1, __ATOMIC_ACQ_REL)) atexit(report_stalls);
  return 1;
}

// What carrier `k` runs, innermost call first, read from its thread's call stack.
static void stall_place(Carrier *k, char *out, size_t size) {
  out[0] = 0;
  CallStack *cs = k->calls;
  if (!cs) return;
  int64_t runs = __atomic_load_n(&cs->runs, __ATOMIC_RELAXED);
  if (runs > FRAMES) runs = FRAMES;
  size_t at = 0;
  for (int64_t i = runs - 1, shown = 0; i >= 0 && shown < 6; i--, shown++) {
    Str *name = cs->frames[i];
    if (!name) break;
    int len = name->len > 120 ? 120 : (int)name->len;
    int w = snprintf(out + at, size - at, "%s%.*s", shown ? " <- " : "", len, name->bytes);
    if (w < 0 || (size_t)w >= size - at) break;
    at += (size_t)w;
  }
  // a task's own frames start at its spawn: where that was
  Context *c = __atomic_load_n(&k->running, __ATOMIC_ACQUIRE);
  const char *origin = c ? c->t_task_origin : NULL;
  if (origin && *origin && at < size) snprintf(out + at, size - at, ", in a task spawned in %s", origin);
}

// (by the ticker, the code that yields at last, or the program's end:
// whichever takes `stall_since` first)
static void stall_ended(Carrier *k, int64_t now) {
  int64_t since = __atomic_exchange_n(&k->stall_since, 0, __ATOMIC_ACQ_REL);
  if (!since) return;
  int64_t took = now - since;
  pthread_mutex_lock(&stalls_lock);
  Stall *found = NULL;
  for (int64_t i = 0; i < nstalls; i++)
    if (!strcmp(stalls[i].where, k->stall_where)) found = &stalls[i];
  if (!found) {
    if (nstalls == capstalls) stalls = realloc(stalls, (size_t)(capstalls = capstalls ? capstalls * 2 : 16) * sizeof *stalls);
    found = &stalls[nstalls++];
    memset(found, 0, sizeof *found);
    memcpy(found->where, k->stall_where, sizeof found->where);
  }
  found->count++;
  found->total_ns += took;
  if (took > found->most_ns) found->most_ns = took;
  pthread_mutex_unlock(&stalls_lock);
  k->stall_looks = 0;
}

static int stall_order(const void *a, const void *b) {
  int64_t x = ((const Stall *)a)->total_ns, y = ((const Stall *)b)->total_ns;
  return x < y ? 1 : x > y ? -1 : 0;
}

static void report_stalls(void) {
  int64_t now = mono_ns();
  pthread_mutex_lock(&carriers_lock);
  for (Carrier *k = all_carriers; k; k = k->next_all) stall_ended(k, now);
  pthread_mutex_unlock(&carriers_lock);
  pthread_mutex_lock(&stalls_lock);
  qsort(stalls, (size_t)nstalls, sizeof *stalls, stall_order);
  fprintf(stderr, "stalls: %lld place%s held a carrier past a time slice\n", (long long)nstalls, nstalls == 1 ? "" : "s");
  for (int64_t i = 0; i < nstalls; i++)
    fprintf(stderr, "  %6lld ms in all, %4lld time%s, longest %6lld ms: %s\n", (long long)(stalls[i].total_ns / 1000000), (long long)stalls[i].count, stalls[i].count == 1 ? " " : "s", (long long)(stalls[i].most_ns / 1000000), stalls[i].where[0] ? stalls[i].where : "(no Strata frame)");
  pthread_mutex_unlock(&stalls_lock);
}

static void *ticker_main(void *arg) {
  (void)arg;
  for (;;) {
    usleep(10000);
    pthread_mutex_lock(&carriers_lock);
    int64_t now = mono_ns();
    for (Carrier *k = all_carriers; k; k = k->next_all) {
      uint64_t s = __atomic_load_n(&k->switches, __ATOMIC_RELAXED);
      _Bool others = __atomic_load_n(&k->nready, __ATOMIC_RELAXED) > 0 || __atomic_load_n(&k->io_waits, __ATOMIC_RELAXED) > 0 || __atomic_load_n(&k->ntimers, __ATOMIC_RELAXED) > 0;
      _Bool due = __atomic_load_n(&k->next_deadline, __ATOMIC_RELAXED) <= now;
      if (stalls_on()) {
        _Bool asked = __atomic_load_n(&k->slice, __ATOMIC_RELAXED);
        if (__atomic_load_n(&k->stall_since, __ATOMIC_ACQUIRE) && (!asked || s != k->seen)) stall_ended(k, now);
        else if (asked && s == k->seen && !__atomic_load_n(&k->stall_since, __ATOMIC_ACQUIRE)) {
          if (++k->stall_looks == 1) stall_place(k, k->stall_where, sizeof k->stall_where);
          __atomic_store_n(&k->stall_since, now - 10000000, __ATOMIC_RELEASE);
        }
      }
      if (((s == k->seen && others) || due) && !k->seeded && !__atomic_load_n(&k->sleeping, __ATOMIC_RELAXED) && !__atomic_load_n(&k->slice, __ATOMIC_RELAXED)) {
        __atomic_store_n(&k->slice, 1, __ATOMIC_RELAXED);
        __atomic_add_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
      }
      k->seen = s;
    }
    pthread_mutex_unlock(&carriers_lock);
  }
  return NULL;
}

static void start_ticker(void) {
  static int32_t started;
  if (__atomic_exchange_n(&started, 1, __ATOMIC_ACQ_REL)) return;
  const char *e = getenv("STRATA_TIME_SLICES");
  if (e && !strcmp(e, "0")) return;
  pthread_t th;
  if (pthread_create(&th, NULL, ticker_main, NULL) == 0) pthread_detach(th);
}

// The running context yields, if the ticker asked its carrier to: what is
// ready on the carrier runs first.
static void yield_slice(Context *c) {
  Carrier *k = c->carrier;
  if (!__atomic_exchange_n(&k->slice, 0, __ATOMIC_RELAXED)) return;
  __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
  if (__atomic_load_n(&k->stall_since, __ATOMIC_ACQUIRE)) stall_ended(k, mono_ns());
  pthread_mutex_lock(&k->lock);
  poll_carrier(k, 0);
  if (k->nready) {
    c->state = CTX_READY;
    save_state(c);
    push_ready(k, c);
    run_next(k, c);
  }
  pthread_mutex_unlock(&k->lock);
}

// ---- waiting for a descriptor ----

// Waits until `fd` is ready for `events` (POLLIN or POLLOUT): 1; 0 when
// cancelled first.
static _Bool cancelled_now(void);
static void timed_begin(const char *what);
static void wait_end(void);
static _Bool park_fd(int fd, short events) {
  Context *c = CUR;
  Carrier *k = c->carrier;
  for (;;) {
    if (cancelled_now()) return 0;
#ifdef __APPLE__
    struct kevent e;
    EV_SET(&e, fd, events & POLLOUT ? EVFILT_WRITE : EVFILT_READ, EV_ADD | EV_ONESHOT, 0, 0, c);
    if (kevent(k->kq, &e, 1, NULL, 0, NULL) != 0) return 1;  // not one kqueue waits on: the call says
    pthread_mutex_lock(&k->lock);
    c->io_ready = 0;
    k->io_waits++;
    pthread_mutex_unlock(&k->lock);
    timed_begin("a wait for input or output");
    park(NULL, 0, 0);
    wait_end();
    pthread_mutex_lock(&k->lock);
    k->io_waits--;
    _Bool ready = c->io_ready;
    pthread_mutex_unlock(&k->lock);
    if (ready) return 1;
    e.flags = EV_DELETE;
    kevent(k->kq, &e, 1, NULL, 0, NULL);
#elif defined(__linux__)
    // (one shot: a descriptor is armed for one wait, then disarmed)
    struct epoll_event e = {.events = (events & POLLOUT ? EPOLLOUT : EPOLLIN) | EPOLLONESHOT, .data.ptr = c};
    if (epoll_ctl(k->kq, EPOLL_CTL_MOD, fd, &e) != 0 && epoll_ctl(k->kq, EPOLL_CTL_ADD, fd, &e) != 0) return 1;
    pthread_mutex_lock(&k->lock);
    c->io_ready = 0;
    k->io_waits++;
    pthread_mutex_unlock(&k->lock);
    timed_begin("a wait for input or output");
    park(NULL, 0, 0);
    wait_end();
    pthread_mutex_lock(&k->lock);
    k->io_waits--;
    _Bool ready = c->io_ready;
    pthread_mutex_unlock(&k->lock);
    if (ready) return 1;
    epoll_ctl(k->kq, EPOLL_CTL_DEL, fd, NULL);
#else
    return 1;
#endif
  }
}

// ---- helper threads for blocking calls ----

typedef struct Job {
  void (*fn)(void *);
  void *arg;
  Context *ctx;
  _Bool done;
  struct Job *next;
} Job;

static pthread_mutex_t jobs_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t jobs_cond = PTHREAD_COND_INITIALIZER;
static Job *jobs_first, *jobs_last;
static int helpers, helpers_idle;
#define HELPERS_MOST 8

#ifdef STRATA_CORE_RT
void strata_memory_thread_end(void);
#endif

static void *helper_main(void *arg) {
  (void)arg;
  for (;;) {
    pthread_mutex_lock(&jobs_lock);
    helpers_idle++;
    while (!jobs_first) pthread_cond_wait(&jobs_cond, &jobs_lock);
    helpers_idle--;
    Job *j = jobs_first;
    jobs_first = j->next;
    if (!jobs_first) jobs_last = NULL;
    pthread_mutex_unlock(&jobs_lock);
    j->fn(j->arg);
    // (under the carrier's lock: the waiting context can't end and go before the wake)
    Context *c = j->ctx;
    pthread_mutex_lock(&c->carrier->lock);
    __atomic_store_n(&j->done, 1, __ATOMIC_RELEASE);
    unpark_held(c);
    pthread_mutex_unlock(&c->carrier->lock);
  }
  return NULL;
}

// Runs `fn(arg)` on a helper thread while this task waits, so the carrier's
// other tasks go on; on this thread when nothing else could run meanwhile.
// It isn't cancelled: the task waits for the call to return.
void strata_blocking(void (*fn)(void *), void *arg) {
  Context *c = cur_context;
  if (!c || c->carrier->own || (__atomic_load_n(&c->carrier->tasks, __ATOMIC_RELAXED) == 0 && !c->t_self_task)) {
    fn(arg);
    return;
  }
  Job j = {fn, arg, c, 0, NULL};
  pthread_mutex_lock(&jobs_lock);
  if (jobs_last) jobs_last->next = &j;
  else jobs_first = &j;
  jobs_last = &j;
  _Bool start = helpers_idle == 0 && helpers < HELPERS_MOST;
  if (start) helpers++;
  pthread_cond_signal(&jobs_cond);
  pthread_mutex_unlock(&jobs_lock);
  if (start) {
    pthread_t th;
    if (pthread_create(&th, NULL, helper_main, NULL) == 0) pthread_detach(th);
  }
  while (!__atomic_load_n(&j.done, __ATOMIC_ACQUIRE)) {
    timed_begin("a blocking call");
    park(NULL, 0, 0);
    wait_end();
  }
}

// A `blocking` `extern c` function's call (codegen's `foreign_call`): the
// function, its integer and pointer arguments as words, its floating-point
// ones, its result (as a word or a double) and which it gives (0 a word, 1
// a double, 2 none, 3 a C string: copied on the helper thread, since a C
// function may give a buffer of its thread's that its next call reuses).
// On arm64 the two kinds go in their own registers, in
// order, so the function is called with all sixteen: it reads its own.
typedef struct {
  void *fn;
  int64_t x[8];
  double d[8];
  int64_t word;
  double real;
  int64_t gives;
} BlockingCall;

typedef int64_t (*WordCall)(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, double, double, double, double, double, double, double, double);
typedef double (*RealCall)(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, double, double, double, double, double, double, double, double);

static void blocking_call_job(void *arg) {
  BlockingCall *c = arg;
  int64_t *x = c->x;
  double *d = c->d;
  if (c->gives == 1) c->real = ((RealCall)c->fn)(x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7], d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7]);
  else c->word = ((WordCall)c->fn)(x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7], d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7]);
  if (c->gives == 3 && c->word) c->word = (int64_t)(uintptr_t)strdup((const char *)(uintptr_t)c->word);
}

// The C string the last `blocking` call on this thread gave, kept until
// the next: the compiled code copies it before anything else runs here.
static _Thread_local char *blocking_reply;

// Calls a `blocking` C function on a helper thread while the task waits.
void strata_blocking_call(BlockingCall *c) {
  strata_blocking(blocking_call_job, c);
  if (c->gives == 3) {
    free(blocking_reply);
    blocking_reply = (char *)(uintptr_t)c->word;
  }
}

// ---- wait queues: the contexts waiting on one thing, first come first ----

typedef struct WaitNode {
  Context *ctx;
  struct WaitNode *next, *prev;
  struct WaitQ *q;
} WaitNode;

typedef struct WaitQ {
  WaitNode *first, *last;
} WaitQ;

static void wq_add(WaitQ *q, WaitNode *n) {
  n->ctx = CUR;
  n->ctx->woken = 0;
  n->q = q;
  n->next = NULL;
  n->prev = q->last;
  if (q->last) q->last->next = n;
  else q->first = n;
  q->last = n;
}

static void wq_remove(WaitNode *n) {
  WaitQ *q = n->q;
  if (!q) return;
  if (n->prev) n->prev->next = n->next;
  else q->first = n->next;
  if (n->next) n->next->prev = n->prev;
  else q->last = n->prev;
  n->q = NULL;
}

// Wakes every context waiting on `q` (holding the lock of what `q` is
// part of): each looks again.
static void wake_q(WaitQ *q) {
  for (WaitNode *n = q->first; n; n = n->next) {
    __atomic_store_n(&n->ctx->woken, 1, __ATOMIC_RELAXED);
    unpark(n->ctx);
  }
}

// Wakes the first context waiting on `q` that isn't woken yet: for one
// value, one receiver. One that leaves without it wakes the next
// (`strata_channel_recv`, `strata_select`).
static void wake_one(WaitQ *q) {
  for (WaitNode *n = q->first; n; n = n->next)
    if (!__atomic_exchange_n(&n->ctx->woken, 1, __ATOMIC_ACQ_REL)) {
      unpark(n->ctx);
      return;
    }
}

#ifndef STRATA_CORE_RT
static void keep_printed(const char *b, size_t n) {
  if (RS->printed_len + n + 1 > RS->printed_cap) RS->printed = realloc(RS->printed, RS->printed_cap = (RS->printed_len + n + 1) * 2);
  memcpy(RS->printed + RS->printed_len, b, n);
  RS->printed_len += n;
  RS->printed[RS->printed_len] = 0;
}
#else
// (core.test's: what a test printed, kept)
void strata_keep_printed(const char *b, int64_t n);
#define keep_printed(b, n) strata_keep_printed((b), (int64_t)(n))
#endif

// Runs test `f`: 0 when it got to its end, 1 after a fault (then
// `strata_test_fault` says which). Each test starts with no call stack, the
// generators' numbers from the start, and nothing printed.
static void forget_senders(void);

// A run inside `strata_test` (a test, a fuzz case): a panic there fails it
// instead of ending the process. Its tasks share it: once one of them
// panics, every thread of the run is cancelled (it stops at its next wait),
// and the end of the task's scope raises the panic in the test's thread.
//
// A supervised task (`spawn supervised e`) is such a boundary too, for
// itself and the tasks below it: its first panic is recorded (kind, message,
// call stack), every thread inside stops, and the task's result is
// `Err(Panic { … })`. Inside one, a panic returns and the code leaves as a
// cancelled task does, dropping what it holds: one in compiled code
// (`strata_panic`), and one the runtime finds in a builtin (`soft_fault`: a
// division by zero, a negative shift, `sqrt` of a negative number, ...: the
// builtin gives back a harmless value, and the compiled code leaves right
// after the call). Only a stack overflow and running out of memory still
// jump out (`strata_fault`), leaving what the task's frames held allocated.
typedef struct Contained {
  int32_t panicked;
  _Bool supervised;
  int32_t kind;     // the first panic (a supervised boundary's)
  Str *msg;
  char *stack;
} Contained;

// (see "knowing when every thread of a run waits", below)
struct Timeline;
struct Task;
typedef struct Waiter {
  _Bool parked;          // waiting (parked), not woken since
  Context *ctx;          // the context it is
  struct Channel *chan;  // the channel it waits on, if one
  const char *what;      // the wait it is in
  _Bool timed;           // its wait ends by itself (a real clock's deadline)
  struct Timeline *vt;   // a `VirtualClock`'s time it waits on, and the deadline
  int64_t vdeadline;
  Str **frames;          // its call stack (its thread's; NULL before it runs)
  int64_t *counts, *runs;
  struct Task *task;     // NULL: the run's first thread
  const char *origin;    // where its task was spawned, if known
  struct Waiter *next, **back;
} Waiter;

typedef struct Run {
  pthread_mutex_t lock;   // its waiters, tasks and scopes, and its virtual time (recursive)
  int64_t active;         // its waiters not parked in a counted wait: 0 is a stuck run
  Waiter *first, **tail;  // in the order they started
  Contained *test;       // the test's boundary (NULL: the program)
  struct Timeline *vtime;  // its `VirtualClock`'s time (made at its first use)
  Waiter root;           // its first thread's
} Run;


static void run_init(Run *r) {
#if defined(PTHREAD_RECURSIVE_MUTEX_INITIALIZER)
  pthread_mutex_t recursive = PTHREAD_RECURSIVE_MUTEX_INITIALIZER;
  r->lock = recursive;
#else
  pthread_mutexattr_t a;
  pthread_mutexattr_init(&a);
  pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&r->lock, &a);
  pthread_mutexattr_destroy(&a);
#endif
}

// (holding the run's lock, but for a new run)
static void add_waiter(Run *r, Waiter *w) {
  if (!r->tail) r->tail = &r->first;
  __atomic_add_fetch(&r->active, 1, __ATOMIC_ACQ_REL);
  w->parked = 0;
  w->next = NULL;
  w->back = r->tail;
  *r->tail = w;
  r->tail = &w->next;
}

// (holding the run's lock) Whether the others are all waiting now: then the
// caller looks for a stuck run.
static _Bool remove_waiter(Run *r, Waiter *w) {
  *w->back = w->next;
  if (w->next) w->next->back = w->back;
  else r->tail = w->back;
  return __atomic_sub_fetch(&r->active, 1, __ATOMIC_ACQ_REL) == 0 && r->first;
}


// The part of a run the C runtime keeps while tasks are its own: the
// boundary its panics stop at (`Contained`) and its threads (`Run`), with
// the caller's kept aside. `strata_test` calls these, core.test's or the
// one below.
// The senders the caller holds are kept aside too: the run starts holding
// none, and the caller holds its own again after it.
typedef struct {
  Contained run, *outer;
  Run trun, *outer_run;
  Waiter *outer_me;
  struct Channel **outer_held;
  int64_t outer_nheld, outer_capheld;
  _Bool outer_seeded;            // the carrier's order before the run (a test's is seeded)
  uint64_t outer_rng;
} RunHold;

void *strata_run_begin(void) {
  catch_overflow();
  RunHold *h = calloc(1, sizeof *h);
  h->outer_held = held;
  h->outer_nheld = nheld;
  h->outer_capheld = capheld;
  held = NULL;
  nheld = capheld = 0;
  h->outer = contained;
  contained = &h->run;
  // its own run: its threads' waits are counted apart from the program's
  h->outer_run = my_run;
  h->outer_me = me;
  h->trun.test = &h->run;
  h->trun.root.frames = CALLS.frames;
  h->trun.root.counts = CALLS.counts;
  h->trun.root.runs = &CALLS.runs;
  h->trun.root.ctx = CUR;
  run_init(&h->trun);
  add_waiter(&h->trun, &h->trun.root);
  // its tasks stay on this carrier, in an order its seed chooses
  Carrier *k = CUR->carrier;
  h->outer_seeded = k->seeded;
  h->outer_rng = k->rng;
  k->seeded = 1;
  const char *replay = getenv("STRATA_SCHEDULE_SEED");
  k->schedule_seed = replay ? (uint64_t)strtoull(replay, NULL, 10) : RS->test_seed;
  k->rng = k->schedule_seed * 0x9E3779B97F4A7C15ull + 1;
  my_run = &h->trun;
  me = &h->trun.root;
  return h;
}

// The run is over (`failed`: a fault left it): 1 when it failed, a panic of
// the run itself (a deadlock) included, which is then the run's fault.
int64_t strata_run_end(void *hold, int64_t failed) {
  RunHold *h = hold;
  forget_senders();
  CUR->carrier->seeded = h->outer_seeded;
  CUR->carrier->rng = h->outer_rng;
  free(held);
  held = h->outer_held;
  nheld = h->outer_nheld;
  capheld = h->outer_capheld;
  contained = h->outer;
  my_run = h->outer_run;
  me = h->outer_me;
  free(h->trun.vtime);
  pthread_mutex_destroy(&h->trun.lock);
  int64_t r = failed;
  if (!failed && h->run.panicked && h->run.msg) {
    r = 1;
    RS->fault_kind = h->run.kind;
    RS->fault_msg = h->run.msg;
    free(RS->fault_stack);
    RS->fault_stack = h->run.stack;
  }
  if (h->run.panicked) __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
  free(h);
  return r;
}

// A run a fault can leave (core.mem's `trap_run` / `trap_leave`): `f` runs
// with `buf` (a `sigjmp_buf`, `trap_size` bytes) set in this frame, which
// lives until `f` is done; `strata_trap_leave(buf)` comes back here: 1.
int64_t strata_trap_run(void *buf, void (*f)(void)) {
  if (sigsetjmp(*(sigjmp_buf *)buf, 1) == 0) {
    f();
    return 0;
  }
  return 1;
}

_Noreturn void strata_trap_leave(void *buf) { siglongjmp(*(sigjmp_buf *)buf, 1); }

int64_t strata_trap_size(void) { return (int64_t)sizeof(sigjmp_buf); }

#ifndef STRATA_CORE_RT
int32_t strata_test(void (*f)(void)) {
  sigjmp_buf here;
  // the caller's own call stack (a compiled host, such as the compiler
  // running compile-time code in its own process, has frames of its own),
  // kept aside while the run's starts from nothing, then put back
  int64_t outer_runs = CALLS.runs, kept = outer_runs < FRAMES ? outer_runs : FRAMES;
  Str **outer_frames = NULL;
  int64_t *outer_counts = NULL;
  if (kept > 0) {
    outer_frames = malloc((size_t)kept * sizeof(Str *));
    outer_counts = malloc((size_t)kept * sizeof(int64_t));
    memcpy(outer_frames, CALLS.frames, (size_t)kept * sizeof(Str *));
    memcpy(outer_counts, CALLS.counts, (size_t)kept * sizeof(int64_t));
  }
  CALLS.runs = 0;
  RS->rng = RS->test_seed;
  RS->printed_len = 0;
  if (RS->printed) RS->printed[0] = 0;
  _Bool capturing = RS->capturing;
  RS->capturing = 1;
  void *hold = strata_run_begin();
  RS->trap = &here;
  _Bool failed = 1;
  if (sigsetjmp(here, 1) == 0) {
    f();
    failed = 0;
  }
  RS->trap = NULL;
  RS->capturing = capturing;
  int32_t r = (int32_t)strata_run_end(hold, failed);
  if (kept > 0) {
    memcpy(CALLS.frames, outer_frames, (size_t)kept * sizeof(Str *));
    memcpy(CALLS.counts, outer_counts, (size_t)kept * sizeof(int64_t));
    free(outer_frames);
    free(outer_counts);
  }
  CALLS.runs = outer_runs;
  return r;
}
#endif

// ---- fuzzing (`strata verify`) ----
//
// A fuzz driver generates a function's arguments and calls it.
// `strata_fuzz` runs one case as `strata_test` runs a test, with the
// generators seeded and a step budget. Each loop iteration and call is a
// step; past the budget is a `Limit` fault.

_Noreturn void strata_fault(int32_t kind, Str *msg);


#ifndef STRATA_CORE_RT
void strata_step(void) {
  if (RS->counting && --RS->steps < 0) {
    RS->counting = 0;
    strata_fault(6, str_c("too many steps"));
  }
}

// The running case's arguments as code, each followed by a 0x1f byte, for
// the compiler (codegen's drivers with `--fuzz-text`). Emptied when a case
// starts.

void strata_fuzz_arg(Str *s) {
  RS->fuzz_args = realloc(RS->fuzz_args, RS->fuzz_args_len + (size_t)s->len + 2);
  memcpy(RS->fuzz_args + RS->fuzz_args_len, s->bytes, (size_t)s->len);
  RS->fuzz_args_len += (size_t)s->len;
  RS->fuzz_args[RS->fuzz_args_len++] = 0x1f;
  RS->fuzz_args[RS->fuzz_args_len] = 0;
}


int32_t strata_fuzz(void (*f)(void), int64_t seed, int64_t budget) {
  RS->fuzz_args_len = 0;
  if (RS->fuzz_args) RS->fuzz_args[0] = 0;
  RS->steps = budget;
  RS->counting = 1;
  RS->test_seed = (uint64_t)seed;
  int32_t r = strata_test(f);
  RS->test_seed = 7;
  RS->counting = 0;
  return r;
}

void strata_seed(int64_t seed) { RS->rng = (uint64_t)seed; }
#endif

// The `Code` capability (std.code): the codebase as typed values, which
// strata writes into this program's memory when it runs one. A built
// program has none.
typedef Str *(*CodeVersion)(void);
typedef void *(*CodeSnapshot)(Str **err);
static CodeVersion code_version;
static CodeSnapshot code_snapshot;
void strata_set_code_host(CodeVersion v, CodeSnapshot s) {
  code_version = v;
  code_snapshot = s;
}

static void no_code(void) { strata_fault(4, str_c("`Codebase` is given only under `strata run` and `strata serve` (a built program has none)")); }

Str *strata_host_code_version(void) {
  if (!code_version) no_code();
  return code_version();
}

// The snapshot, or NULL and the failure in `*err`.
void *strata_host_code_snapshot(Str **err) {
  if (!code_snapshot) no_code();
  return code_snapshot(err);
}

#ifndef STRATA_CORE_RT
// Values the host wrote into memory for compiled code to take:
// `strata_run_call`'s arguments.
void strata_set_given(int64_t *g) { RS->given = g; }
int64_t strata_given(int64_t i) { return RS->given[i]; }

// Compile-time code's value, handed over by `strata.ct.N`, for the compiler
// to read.
void strata_ct_keep(int64_t v) { RS->ct_kept = v; }
int64_t strata_ct_kept(void) { return RS->ct_kept; }
#endif

// The running case's arguments (`strata_fuzz_arg`'s), for strata.
const char *strata_fuzz_args(void) { return RS->fuzz_args ? RS->fuzz_args : ""; }

// The last test's fault: its kind, message and call stack, and what it printed.
const char *strata_test_kind(void) { return KINDS[RS->fault_kind & 255]; }
Str *strata_test_message(void) { return RS->fault_msg; }
const char *strata_test_stack(void) { return RS->fault_stack ? RS->fault_stack : ""; }
const char *strata_test_printed(void) { return RS->printed ? RS->printed : ""; }

// A fault kind, plus 256 when no call stack is shown for it.
static void finish_open_scopes(void);
struct Contained;
static void panic_contained(struct Contained *c);
static void record_panic(struct Contained *c, int32_t kind, Str *msg, char *stack);
static char *panic_stack(void);

// A fault: of this thread (`task_stack` NULL), or of a task it started
// (raised here by `await` or the end of its scope), whose call stack then
// follows this thread's. Caught by a trap (a test, a task), every task this
// thread started finishes first.

// What core.fault's `strata_fault_at` asks of the C runtime while tasks and
// output are its own (core.mem's builtins): where this thread's task was
// spawned, a caught fault's effect on the run's tasks, stdout flushed (and
// held: no other thread prints after a fault ends the program), a write to a
// file descriptor, the end of the process, a thread that only waits.
char *strata_task_origin(void) { return task_origin; }

void strata_contain_fault(int64_t kind, Str *msg) {
  // (a test's tasks stop, rather than wait for what won't come; a
  // supervised task's panic is kept for its result)
  if (contained && contained->supervised) record_panic(contained, (int32_t)kind & 255, msg, (kind & 256) ? strdup("") : panic_stack());
  else if (contained) panic_contained(contained);
  finish_open_scopes();
}

void strata_out_flush(void) {
  flockfile(stdout);
  fflush(stdout);
}

void strata_fd_write(int64_t fd, const char *p, int64_t n) {
  while (n > 0) {
    ssize_t w = write((int)fd, p, (size_t)n);
    if (w <= 0) break;
    p += w;
    n -= w;
  }
}

_Noreturn void strata_process_exit(int64_t code) { exit((int)code); }

_Noreturn void strata_thread_park(void) {
  for (;;) pause();
}

#ifndef STRATA_CORE_RT
static _Noreturn void fault_at(int32_t kind, Str *msg, char *task_stack) {
  char *stack = NULL;
  if (!(kind & 256)) {
    char *here = stack_text();
    if (!task_stack && task_origin && !RS->trap) {
      // a panic in a task, ending the program: where it was spawned, then where it is
      stack = malloc(strlen(task_origin) + strlen(here) + 16);
      sprintf(stack, "%s%sspawn%s%s", task_origin, *task_origin ? " -> " : "", *here ? " -> " : "", here);
      free(here);
    } else if (task_stack) {
      stack = malloc(strlen(here) + strlen(task_stack) + 16);
      sprintf(stack, "%s%sspawn%s%s", here, *here ? " -> " : "", *task_stack ? " -> " : "", task_stack);
      free(here);
    } else {
      stack = here;
    }
  }
  free(task_stack);
  if (RS->trap) {
    // (a test's tasks stop, rather than wait for what won't come; a
    // supervised task's panic is kept for its result)
    if (contained && contained->supervised) record_panic(contained, kind & 255, msg, (kind & 256) ? strdup("") : panic_stack());
    else if (contained) panic_contained(contained);
    finish_open_scopes();
    RS->fault_kind = kind;
    RS->fault_msg = msg;
    free(RS->fault_stack);
    RS->fault_stack = stack;
    siglongjmp(*RS->trap, 1);
  }
  // a panic ends the program, whichever thread it is in (the first to
  // panic reports; another waits for the end)
  static int32_t ending;
  if (__atomic_exchange_n(&ending, 1, __ATOMIC_ACQ_REL)) for (;;) pause();
  flockfile(stdout);  // (no other thread prints after this)
  fflush(stdout);
  fprintf(stderr, "fault (%s): %.*s\n", KINDS[kind & 255], (int)msg->len, msg->bytes);
  if (stack && *stack) fprintf(stderr, "    stack: %s\n", stack);
  exit(101);
}

_Noreturn void strata_fault(int32_t kind, Str *msg) { fault_at(kind, msg, NULL); }
#else
// (core.fault's)
_Noreturn void strata_fault_at(int32_t kind, Str *msg, char *task_stack);
#define fault_at(k, m, t) strata_fault_at((k), (m), (t))
#endif


// ---- tasks (`scope`, `spawn`, `await`) ----
//
// A task runs on a thread of its own. Its closure (holding what it
// captured) and its result belong to its scope: the end of the scope waits
// for every task, then drops them. A panic in a task ends the program, as
// anywhere; inside a test it fails the test (see `Contained`).
//
// Cancelling a task (a `race`'s losers) stops it at its next wait: `send`,
// `recv`, `select` and `await` give up, and the compiled code leaves each
// function as `return` would, dropping what it holds (codegen's cancel
// points), so nothing runs after the wait and nothing leaks. A task is
// cancelled when it or a task above it (the one that spawned it, ...) is.



// A channel is under its own lock; a task's end and its scope, under its
// run's.

typedef struct Channel {
  pthread_mutex_t lock;      // everything below
  int64_t cap;               // room for values waiting (0: a send waits for its receiver)
  int64_t *items;            // a ring of slots
  int64_t *tickets;          // each slot's ticket, from `push_item`
  int64_t head, len, size;
  int64_t senders;           // copies of the sender not closed yet: one per task holding it
  int64_t ends;              // its ends (`End`) not dropped yet, on every thread
  int64_t holds;             // entries for it in threads' `held` and tasks' `shares`
  int64_t sent;              // values sent so far: the last ticket
  int64_t waiting;           // receivers waiting (an unbuffered send in a `select` can go)
  void (*drop)(int64_t);     // drops a value left in it (NULL: nothing to drop)
  WaitQ receiving, sending;  // contexts waiting on it to receive, to send
  int64_t receivers;         // receiver ends not dropped yet, on every thread: none left, `send` gives `Err(Closed)`
} Channel;

// A channel's end, as the compiled code holds it (a `Sender` or a
// `Receiver`): a counted object of its thread pointing at the channel. An
// end crossing to another thread is a new end (`strata_channel_cross`),
// so no two threads count one; the channel counts its ends under its lock.
typedef struct {
  Channel *c;
  _Bool closed;  // this thread closed its copy of the sender through it
  _Bool sends;   // a sender (else a receiver)
} End;

static Channel *chan_of(void *e) { return ((End *)e)->c; }

// The senders this thread holds a copy of and hasn't closed (`held`,
// above): the channels it made, or a task's shares (`strata_spawn`).

static void hold_sender(Channel *c) {
  if (nheld == capheld) held = realloc(held, (size_t)(capheld = capheld ? capheld * 2 : 8) * sizeof *held);
  held[nheld++] = c;
}

static _Bool holds_sender(Channel *c) {
  for (int64_t i = 0; i < nheld; i++)
    if (held[i] == c) return 1;
  return 0;
}

// One entry for `c` in a `held` or `shares` fewer, under its lock:
// whether `c` is to be freed (`free_channel`, after unlocking).
static _Bool unhold_channel(Channel *c) { return --c->holds == 0 && c->ends == 0; }

static void free_channel(Channel *c) {
  pthread_mutex_destroy(&c->lock);
  free(c->items);
  free(c->tickets);
  free(c);
}

// A run's senders it didn't close, at its end: not held any more.
static void forget_senders(void) {
  int64_t n = 0;
  for (int64_t i = 0; i < nheld; i++) {
    Channel *c = held[i];
    pthread_mutex_lock(&c->lock);
    _Bool gone = unhold_channel(c);
    pthread_mutex_unlock(&c->lock);
    if (gone) held[n++] = c;
  }
  for (int64_t i = 0; i < n; i++) free_channel(held[i]);
  nheld = 0;
}

// Removes `c` from the senders this thread holds; whether it held it.
static _Bool unhold_sender(Channel *c) {
  for (int64_t i = 0; i < nheld; i++)
    if (held[i] == c) {
      held[i] = held[--nheld];
      return 1;
    }
  return 0;
}

// ---- knowing when every thread of a run waits ----
//
// A run is the program, or one `strata test` or fuzz case: its first thread
// and every task started under it. Each has a `Waiter` in its run's list,
// from its `spawn` to its end. A thread about to wait in a Strata wait (a
// `recv`, `send`, `select`, `await`, the end of a `scope`, a sleep) says so
// (`wait_begin`), and stops saying so when it wakes (`wait_end`), or when
// something unparks it. The run counts the contexts not in such a wait
// (`active`); the park that takes it to 0 looks at every waiter.
// When the last thread of a run starts to wait and no wait ends by itself (a
// real clock's deadline), nothing can happen any more: a virtual clock's time
// jumps to its next deadline (`stuck`), or, if none waits on one, that is a
// deadlock, a panic. Host I/O (the console, files) isn't a wait here: a
// thread in it can still go on by itself.
// This thread's run: the program's is made at its first wait or `spawn`.
static Run *this_run(void) {
  if (!my_run) {
    Run *r = calloc(1, sizeof *r);
    run_init(r);
    r->root.frames = CALLS.frames;
    r->root.counts = CALLS.counts;
    r->root.runs = &CALLS.runs;
    r->root.ctx = CUR;
    add_waiter(r, &r->root);
    my_run = r;
    me = &r->root;
  }
  return my_run;
}


// The running context's call stack, for the deadlock report: the live one
// while it runs, the one kept in its context once it is parked.
static void waiter_parked(Context *c) {
  Waiter *w = c->t_me;
  if (!w) return;
  w->frames = c->calls_frames;
  w->counts = c->calls_counts;
  w->runs = &c->calls_runs;
}

static void waiter_woken(Context *c) {
  if (c->t_me) __atomic_store_n(&c->t_me->parked, 0, __ATOMIC_RELAXED);
}

// The run's count a park of `c` takes one from: its run's `active`, when
// its wait is one that can't end by itself.
static int64_t *counted_wait(Context *c) {
  Waiter *w = c->t_me;
  Run *r = c->t_my_run;
  if (!w || !r || !__atomic_load_n(&w->parked, __ATOMIC_RELAXED) || w->timed) return NULL;
  return &r->active;
}

static _Bool stuck_run(Run *r, Waiter *self);
static _Bool stuck_at_park(Context *c) { return stuck_run(c->t_my_run, c->t_me); }

static void waiter_live(Waiter *w) {
  w->frames = CALLS.frames;
  w->counts = CALLS.counts;
  w->runs = &CALLS.runs;
  w->ctx = CUR;
}

// About to wait (holding the lock of what it waits on), on what `what`
// names and, for a `VirtualClock`, its time and deadline. Its park looks
// for a stuck run when it is the run's last context to wait.
static void wait_begin_v(const char *what, struct Timeline *vt, int64_t vdeadline) {
  this_run();
  waiter_live(me);
  me->what = what;
  me->timed = 0;
  me->vt = vt;
  me->vdeadline = vdeadline;
  __atomic_store_n(&me->parked, 1, __ATOMIC_RELAXED);
}

static void wait_begin(const char *what) { wait_begin_v(what, NULL, 0); }

// About to wait for something that ends by itself (a real clock's deadline,
// a descriptor, a helper thread's call).
static void timed_begin(const char *what) {
  this_run();
  waiter_live(me);
  me->what = what;
  me->timed = 1;
  me->vt = NULL;
  __atomic_store_n(&me->parked, 1, __ATOMIC_RELAXED);
}

static void wait_end(void) {
  if (me) {
    __atomic_store_n(&me->parked, 0, __ATOMIC_RELAXED);
    me->chan = NULL;
  }
}

// One wait on `q` (holding `lock`, what `q` is part of), counted.
#define WAIT_ON(q, what, lock) \
  do { \
    WaitNode node_; \
    wq_add((q), &node_); \
    wait_begin(what); \
    park_on(lock); \
    wait_end(); \
    wq_remove(&node_); \
  } while (0)

// One wait on channel `c`: the deadlock report says how many copies of its sender are left.
#define WAIT_CHAN(c, q, what) \
  do { \
    WaitNode node_; \
    wq_add((q), &node_); \
    this_run(); \
    me->chan = (c); \
    wait_begin(what); \
    park_on(&(c)->lock); \
    wait_end(); \
    wq_remove(&node_); \
  } while (0)

// A task's handle, as the compiled code holds it: a counted block of its
// thread pointing at the task (`TaskEnd`), as a channel's end is. A handle
// crossing to another thread is a new one (`strata_task_cross`). The task
// counts its handles (`ends`) under its run's lock, and is freed once its scope
// has ended and no handle is left. Code from an older compiler holds the
// task itself (`strata_task_start`): the task's first word (`TASK_MARK`)
// tells the two apart.
#define TASK_MARK 0x5441534b4d41524bull

typedef struct Task {
  uint64_t mark;              // TASK_MARK
  Context *ctx;               // its context, until it ends
  WaitQ waiters;              // contexts waiting for its end
  struct TaskScope *scope_of; // the scope it is listed in (NULL: taken out, freed at its end)
  struct Task *prev;          // before it in its scope's list
  void *clo;                  // the closure: its function, its drop, ...
  void (*run)(void *, void *);  // calls the closure, stores the result
  void (*drop)(void *);       // drops a stored result (NULL: nothing to drop)
  int64_t out;                // the result (every compiled value fits)
  _Bool joined, faulted, capturing, counting;
  int32_t kind;
  Str *msg;
  char *stack, *printed;
  size_t printed_len;
  uint64_t seed;
  int64_t steps, *given;
  Channel **shares;           // the senders it holds a copy of
  int64_t nshares;
  _Bool done;                 // finished (set under its run's lock)
  int32_t cancel;             // told to stop (counted in `strata_cancel_any`)
  _Bool cancelled_out;        // stopped by a cancellation: no result
  struct Task *parent;        // the task that spawned it (NULL: the main thread)
  Contained *inside;          // the boundary it runs in (a test, a supervised task), if any
  void (*fail)(void *, Str *, Str *, Str *);  // a supervised task's: stores `Err(Panic { … })`
  Contained boundary;         // a supervised task's own
  char *origin;               // the call stack where it was spawned
  Run *run_of;                // the run it belongs to
  Waiter w;                   // its place in that run's list
  _Bool shared;               // its handle crossed to another thread: each `await` copies the result
  _Bool counted;              // its handles are counted (`strata_task_begin`)
  int64_t ends;               // its handles not dropped yet, on every thread
  _Bool released;             // its scope ended while handles were left
  struct Task *next;
} Task;

typedef struct {
  Task *t;
} TaskEnd;

static Task *task_of(void *h) { return *(uint64_t *)h == TASK_MARK ? (Task *)h : ((TaskEnd *)h)->t; }

typedef struct TaskScope {
  Task *first, *last;
  struct TaskScope *up;
  int64_t alone_ended;  // tasks freed at their end, counted out at its end (`forget_task`)
} TaskScope;


// Whether the code context `c` runs should stop at its next cancellation point.
static _Bool ctx_cancelled(Context *c) {
  if (c->t_contained && __atomic_load_n(&c->t_contained->panicked, __ATOMIC_RELAXED)) return 1;
  for (Task *t = c->t_self_task; t; t = t->parent)
    if (__atomic_load_n(&t->cancel, __ATOMIC_RELAXED)) return 1;
  return 0;
}

static _Bool cancelled_now(void) { return ctx_cancelled(CUR); }

// Whether this task should stop: a cancellation point of the compiled code
// (after a wait or a call, at a loop's back edge, at a function's entry).
// A carrier the ticker asked to yield yields here first.
_Bool strata_cancelled(void) {
  Context *c = cur_context;
  if (c && __atomic_load_n(&c->carrier->slice, __ATOMIC_RELAXED)) yield_slice(c);
  return cancelled_now();
}

// A yield point alone, for code that can't leave early.
void strata_yield_point(void) {
  Context *c = cur_context;
  if (c && __atomic_load_n(&c->carrier->slice, __ATOMIC_RELAXED)) yield_slice(c);
}

// Unparks every context of run `r` that is to stop (holding the run's lock).
static void wake_cancelled(Run *r) {
  if (!r) return;
  for (Waiter *w = r->first; w; w = w->next)
    if (w->ctx && ctx_cancelled(w->ctx)) unpark(w->ctx);
}

// The compiled code left a function because of a cancellation.
void strata_unwound(void) { unwound = 1; }

// ---- waiting for input, cancellably ----
//
// A host read (stdin's `read_line`; a socket's, with std.net) waits for its
// descriptor through the carrier's kqueue (`park_fd`): the carrier runs its
// other tasks meanwhile, and a cancellation unparks it, so the read gives
// up and the compiled code leaves (`cancel_point`), as after any other wait.
// The program's own code, with no task on its carrier, reads directly.

static _Bool wait_readable(int fd) {
  if (!self_task && !contained && __atomic_load_n(&CUR->carrier->tasks, __ATOMIC_RELAXED) == 0) return 1;
  return park_fd(fd, POLLIN);
}

// Tell a task to stop (under its run's lock; the caller wakes it: `wake_cancelled`).
static void cancel_task(Task *t) {
  if (t->done || t->cancel) return;
  __atomic_store_n(&t->cancel, 1, __ATOMIC_RELAXED);
  __atomic_add_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
}

// A race's losers: every task of the scope not finished yet.
void strata_scope_cancel(TaskScope *s) {
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  for (Task *t = s->first; t; t = t->next) cancel_task(t);
  wake_cancelled(r);
  pthread_mutex_unlock(&r->lock);
}

// A panic inside a boundary (a test, a supervised task): every thread
// inside stops; the first panic's kind, message and stack are kept (the
// strings are the boundary's; `msg` NULL: not known here).
static void record_panic(Contained *c, int32_t kind, Str *msg, char *stack) {
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  if (!c->panicked) {
    c->panicked = 1;
    c->kind = kind;
    c->msg = msg;
    c->stack = stack;
    __atomic_add_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
  } else {
    free(stack);
  }
  wake_cancelled(r);
  pthread_mutex_unlock(&r->lock);
}

static void panic_contained(Contained *c) { record_panic(c, 4, NULL, NULL); }

// Where a panic happened, from `main` through each `spawn`.
static char *panic_stack(void) {
  char *here = stack_text();
  if (!task_origin) return here;
  char *s = malloc(strlen(task_origin) + strlen(here) + 16);
  sprintf(s, "%s%sspawn%s%s", task_origin, *task_origin ? " -> " : "", *here ? " -> " : "", here);
  free(here);
  return s;
}

// A panic in compiled code. Inside a supervised task it is recorded as the
// task's, and the code then leaves its functions. Anywhere else it ends the
// program, or the test, as `strata_fault` does.
void strata_panic(int32_t kind, Str *msg) {
  if (contained && contained->supervised) {
    record_panic(contained, kind & 255, msg, (kind & 256) ? strdup("") : panic_stack());
    return;
  }
  fault_at(kind, msg, NULL);
}

// A panic a builtin finds (a division by zero, `ord` of a long string, ...).
// Inside a supervised task it is recorded as the task's, and this returns 1.
// The builtin then gives back a harmless value (0, an empty string), which
// the compiled code never uses: it checks for the panic right after the
// call and leaves. Anywhere else it ends the program, or the test, as
// `strata_fault` does.
static _Bool soft_fault(int32_t kind, Str *msg) {
  if (contained && contained->supervised) {
    record_panic(contained, kind & 255, msg, (kind & 256) ? strdup("") : panic_stack());
    return 1;
  }
  fault_at(kind, msg, NULL);
}

// `soft_fault` for core.rt (core.mem's `raw_fault`), which takes `msg`.
_Bool strata_soft_fault(int64_t kind, Str *msg) { return soft_fault((int32_t)kind, msg); }

// The empty string a builtin gives back after a contained panic: a
// constant (a count of 0), never freed.
static int64_t no_str_words[2] = {0, 0};
#define NO_STR ((Str *)&no_str_words[1])

// Whether the function just called was left by a cancellation or a
// supervised task's panic (it gave no result).
_Bool strata_was_unwound(void) { return unwound; }

static void unlink_task(Task *t);
static void forget_task(void);
static _Bool stuck_run(struct Run *r, struct Waiter *self);

// A task's code, on its own context. At its end its copies of senders
// close (section 9.3: on any path, with no panic), whoever waits for it is
// woken, and the context goes; the task itself is freed now when its
// handle is gone, else when the last handle or its scope goes.
static void task_main(void *arg) {
  Task *t = arg;
  RS->started = 1;
  RS->rng = t->seed;
  RS->test_seed = 7;
  RS->capturing = t->capturing;
  RS->counting = t->counting;
  RS->steps = t->steps;
  RS->given = t->given;
  for (int64_t i = 0; i < t->nshares; i++) hold_sender(t->shares[i]);
  self_task = t;
  contained = t->inside;
  task_origin = t->origin;
  unwound = 0;
  Run *r = t->run_of;
  pthread_mutex_lock(&r->lock);
  my_run = r;
  me = &t->w;
  waiter_live(&t->w);
  pthread_mutex_unlock(&r->lock);
  // outside a test a panic ends the program (no trap); inside one it ends the task
  sigjmp_buf here;
  RS->trap = contained ? &here : NULL;
  if (!contained || sigsetjmp(here, 1) == 0) {
    t->run(t->clo, &t->out);
    t->cancelled_out = unwound;
    if (strata_release(t->clo)) ((void (*)(void *))(uintptr_t)((int64_t *)t->clo)[1])(t->clo);
    t->clo = NULL;
  } else if (!t->fail) {
    t->faulted = 1;
    t->kind = RS->fault_kind;
    t->msg = RS->fault_msg;
    t->stack = RS->fault_stack;
    RS->fault_stack = NULL;
    panic_contained(contained);
  }
  RS->trap = NULL;
  // a supervised task that panicked: its result is the panic
  if (t->fail && t->boundary.panicked) {
    Contained *b = &t->boundary;
    Str *msg = b->msg ? b->msg : str_c("a task below it panicked");
    t->fail(&t->out, str_c(KINDS[b->kind & 255]), msg, str_c(b->stack ? b->stack : ""));
    free(b->stack);
    t->cancelled_out = 0;
    __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
  }
  t->printed = RS->printed;
  t->printed_len = RS->printed_len;
  RS->printed = NULL;
  RS->printed_len = RS->printed_cap = 0;
  int64_t gone = 0;
  for (int64_t i = 0; i < nheld; i++) {
    Channel *ch = held[i];
    pthread_mutex_lock(&ch->lock);
    ch->senders--;
    wake_q(&ch->receiving);
    _Bool last = unhold_channel(ch);
    pthread_mutex_unlock(&ch->lock);
    if (last) held[gone++] = ch;
  }
  nheld = 0;
  pthread_mutex_lock(&r->lock);
  self_task = NULL;
  contained = NULL;
  task_origin = NULL;
  Carrier *k = CUR->carrier;
  __atomic_sub_fetch(&k->tasks, 1, __ATOMIC_RELAXED);
  // freed at its end: nothing awaits it any more, and nothing it printed is kept
  _Bool alone = t->counted && t->ends == 0 && !t->faulted && !t->printed && t->scope_of;
  if (alone) {
    t->scope_of->alone_ended++;
    unlink_task(t);
    me = NULL;
    my_run = NULL;
    if (remove_waiter(r, &t->w)) stuck_run(r, NULL);
  }
  t->ctx = NULL;
  pthread_mutex_unlock(&r->lock);
  for (int64_t i = 0; i < gone; i++) free_channel(held[i]);
  if (alone) {
    if (t->cancel) __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
    free_task(t);
  }
#ifdef STRATA_CORE_RT
  // a carrier of the scheduler's own gives its free lists and tallies back,
  // before anyone sees the end (the last task's join ends the threaded mode)
  if (k->worker) strata_memory_thread_end();
#endif
  if (!alone) {
    pthread_mutex_lock(&r->lock);
    // (counted in its run until now: it ran until here, so it wasn't waiting)
    _Bool all_wait = remove_waiter(r, &t->w);
    me = NULL;
    my_run = NULL;
    t->done = 1;
    wake_q(&t->waiters);
    // the others may all be waiting now: a virtual clock moves, or that is a deadlock
    if (all_wait) stuck_run(r, NULL);
    pthread_mutex_unlock(&r->lock);
  }
  context_exit();
}

// One task fewer that `join` will see: the last one ends the threaded mode.
static void forget_task(void) {
  if (__atomic_sub_fetch(&live_tasks, 1, __ATOMIC_RELAXED) == 0) set_threaded(0);
}

// Takes `t` out of its scope's list (holding its run's lock).
static void unlink_task(Task *t) {
  TaskScope *s = t->scope_of;
  if (t->prev) t->prev->next = t->next;
  else s->first = t->next;
  if (t->next) t->next->prev = t->prev;
  else s->last = t->prev;
  t->scope_of = NULL;
  t->next = t->prev = NULL;
}

void *strata_scope_begin(void) {
  TaskScope *s = calloc(1, sizeof *s);
  if (!s) strata_fault(6, str_c("out of memory"));
  s->up = open_scopes;
  open_scopes = s;
  return s;
}

// A task of the innermost scope open on this thread: the checker allows a
// `spawn` only inside a `scope` (a lambda's included, as a comprehension's
// body, which runs there).
// The closure `clo` is the task's alone: the compiled code moved or copied
// what it captures (its `cross:T` helpers) before this call. `shares` are
// the sender ends it captured.
void *strata_task_start(void *clo, void (*run)(void *, void *), void (*drop)(void *), void (*fail)(void *, Str *, Str *, Str *), End **shares, int64_t nshares) {
  TaskScope *s = open_scopes;
  if (!s) strata_fault(4, str_c("`spawn` ran outside its `scope` (a closure that spawns was called after the scope ended)"));
  Task *t = calloc(1, sizeof *t);
  if (!t) strata_fault(6, str_c("out of memory"));
  t->mark = TASK_MARK;
  t->clo = clo;
  t->run = run;
  t->drop = drop;
  // the task's numbers: from this thread's, so a run repeats
  RS->rng = RS->rng * 6364136223846793005ULL + 1442695040888963407ULL;
  t->seed = RS->rng ^ (RS->rng >> 29);
  t->capturing = RS->capturing;
  t->counting = RS->counting;
  t->steps = RS->steps;
  t->given = RS->given;
  t->parent = self_task;
  t->inside = contained;
  if (fail) {
    t->fail = fail;
    t->boundary.supervised = 1;
    t->inside = &t->boundary;
  }
  {
    // for a panic's call stack: this task's origin, then where it is
    char *here = stack_text();
    if (task_origin) {
      t->origin = malloc(strlen(task_origin) + strlen(here) + 16);
      sprintf(t->origin, "%s%sspawn%s%s", task_origin, *task_origin ? " -> " : "", *here ? " -> " : "", here);
      free(here);
    } else {
      t->origin = here;
    }
  }
  // a copy of each sender it captured that this thread still holds: the
  // task's, to close (one this thread closed stays closed for it too)
  if (nshares) {
    t->shares = malloc((size_t)nshares * sizeof *shares);
    for (int64_t i = 0; i < nshares; i++)
      if (holds_sender(shares[i]->c)) {
        Channel *ch = shares[i]->c;
        pthread_mutex_lock(&ch->lock);
        ch->senders++;
        ch->holds++;
        pthread_mutex_unlock(&ch->lock);
        t->shares[t->nshares++] = ch;
      }
  }
  if (__atomic_fetch_add(&live_tasks, 1, __ATOMIC_RELAXED) == 0) set_threaded(1);
#ifdef STRATA_CORE_RT
  // this thread's open arenas are kept: the task may hold their objects
  strata_memory_spawning();
#endif
  // counted in its run from now: a task not started yet isn't waiting
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  t->run_of = r;
  t->w.task = t;
  t->w.origin = t->origin;
  add_waiter(r, &t->w);
  pthread_mutex_unlock(&r->lock);
  start_ticker();
  Carrier *home = place_task();
  Context *c = new_context(home, task_main, t);
  pthread_mutex_lock(&r->lock);
  t->ctx = c;
  t->scope_of = s;
  t->prev = s->last;
  if (s->last) s->last->next = t;
  else s->first = t;
  s->last = t;
  __atomic_add_fetch(&home->tasks, 1, __ATOMIC_RELAXED);
  unpark(c);
  pthread_mutex_unlock(&r->lock);
  return t;
}

// A task, started as `strata_task_start` starts it, and its first handle.
void *strata_heap_alloc(int64_t n);
void *strata_task_begin(void *clo, void (*run)(void *, void *), void (*drop)(void *), void (*fail)(void *, Str *, Str *, Str *), End **shares, int64_t nshares) {
  Task *t = strata_task_start(clo, run, drop, fail, shares, nshares);
  TaskEnd *e = strata_heap_alloc(sizeof(TaskEnd));
  e->t = t;
  pthread_mutex_lock(&t->run_of->lock);
  t->counted = 1;
  t->ends = 1;
  pthread_mutex_unlock(&t->run_of->lock);
  return e;
}

// For code from a compiler that marked what crosses to a task shared (a
// bootstrap's first stage, built by such a seed): its marks froze it
// (`strata_share`), so the task starts as any.
void *strata_spawn_shared(void *clo, void (*run)(void *, void *), void (*drop)(void *), void (*fail)(void *, Str *, Str *, Str *), End **shares, int64_t nshares) {
  return strata_task_start(clo, run, drop, fail, shares, nshares);
}

static void join(Task *t);

// For code from a compiler that neither copies nor marks what crosses to a
// task (a bootstrap's first stage, built by a release from before tasks
// counted their own objects): the task runs to its end before this
// returns, so no two threads ever run such code at once. Slower, and a
// task waiting for its parent would wait forever; the compiler's own tasks
// never do.
void *strata_spawn(void *clo, void (*run)(void *, void *), void (*drop)(void *), void (*fail)(void *, Str *, Str *, Str *), End **shares, int64_t nshares) {
  Task *t = strata_task_start(clo, run, drop, fail, shares, nshares);
  pthread_mutex_lock(&t->run_of->lock);
  while (!t->done) WAIT_ON(&t->waiters, "a task of older code", &t->run_of->lock);
  pthread_mutex_unlock(&t->run_of->lock);
  join(t);
  return t;
}

// Once a task has ended: counted out of the live ones, what it printed
// kept (a test's). It waits for the end when it must (after a fault).
static void join(Task *t) {
  Run *r = t->run_of;
  pthread_mutex_lock(&r->lock);
  while (!t->done) WAIT_ON(&t->waiters, "the end of a task", &r->lock);
  _Bool first = !t->joined;
  t->joined = 1;
  pthread_mutex_unlock(&r->lock);
  if (!first) return;
  forget_task();
  if (t->printed) {
    if (RS->capturing) keep_printed(t->printed, t->printed_len);
    free(t->printed);
    t->printed = NULL;
  }
}

// A finished task's result and record.
static void free_task(Task *t) {
  if (!t->faulted && !t->cancelled_out && t->drop) t->drop(&t->out);
  free(t->origin);
  free(t->stack);
  free(t->shares);
  free(t);
}

// Drop a finished scope's tasks: each closure, then each result and record.
// A task with handles left is kept, with its result, until the last is
// dropped (`strata_task_drop`): an `await` may come after the scope's end,
// on this thread or another. Code from an older compiler doesn't count its
// handles: its tasks are kept when a handle crossed (`strata_task_share`).
// `leaving`: a fault leaves the code holding the handles, which are never
// dropped: every task goes.
static void release_scope(TaskScope *s, _Bool leaving) {
  for (Task *t = s->first, *next; t; t = next) {
    next = t->next;
    Run *r = t->run_of;
    pthread_mutex_lock(&r->lock);
    _Bool kept = !leaving && (t->counted ? t->ends > 0 : t->shared);
    if (kept) t->released = 1;
    t->scope_of = NULL;
    pthread_mutex_unlock(&r->lock);
    if (t->cancel) __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
    t->cancel = 0;
    if (t->clo && strata_release(t->clo)) ((void (*)(void *))(uintptr_t)((int64_t *)t->clo)[1])(t->clo);
    t->clo = NULL;
    if (!kept) free_task(t);
  }
  free(s);
}

// One holder of handle `e` fewer. The last frees it; the task's last
// handle frees the task once its scope has ended, or once it has ended
// itself (it leaves its scope's list then).
void strata_task_drop(TaskEnd *e) {
  if (!strata_release(e)) return;
  Task *t = e->t;
  strata_free(e);
  Run *r = t->run_of;
  pthread_mutex_lock(&r->lock);
  --t->ends;
  _Bool last = t->ends == 0 && t->released;
  _Bool alone = t->ends == 0 && !t->released && t->done && !t->faulted && !t->printed && t->scope_of;
  if (alone && !t->joined) t->scope_of->alone_ended++;
  if (alone) unlink_task(t);
  t->joined |= alone;
  pthread_mutex_unlock(&r->lock);
  if (alone && t->cancel) __atomic_sub_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
  if (last || alone) free_task(t);
}

// Handle `e` crossing to another thread, as `strata_channel_cross` crosses
// a channel's end: `e` itself when it isn't counted, is held once and moves
// (`own`), or is frozen (the task is then never freed); else a new handle
// of the same task, held once, and `e` loses the caller's holder when
// `own`.
void *strata_cross_flat(void *p, _Bool own);
_Bool strata_freezing(void);
TaskEnd *strata_task_cross(TaskEnd *e, _Bool own) {
  int64_t v = *count_of(e);
  if (v <= 0 || (own && v == 1) || strata_freezing()) return strata_cross_flat(e, own);
  TaskEnd *n = strata_heap_alloc(sizeof(TaskEnd));
  n->t = e->t;
  pthread_mutex_lock(&n->t->run_of->lock);
  n->t->ends++;
  pthread_mutex_unlock(&n->t->run_of->lock);
  if (own) *count_of(e) = v - 1;
  return n;
}

void strata_scope_end(TaskScope *s) {
  // (a wait like the others: its tasks may all be waiting too)
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  // (from the first task not ended: one held while waiting stays listed)
  for (Task *t = s->first;;) {
    while (t && t->done) t = t->next;
    if (!t) break;
    t->ends++;
    WAIT_ON(&t->waiters, "the end of a `scope`", &r->lock);
    t->ends--;
  }
  pthread_mutex_unlock(&r->lock);
  for (Task *t = s->first; t; t = t->next) join(t);
  open_scopes = s->up;
  for (int64_t i = 0; i < s->alone_ended; i++) forget_task();
  for (Task *t = s->first; t; t = t->next) {
    // (inside a supervised task the panic is its own: the code leaves, cancelled)
    if (t->faulted && !(contained && contained->supervised)) {
      Str *msg = t->msg;
      int32_t kind = t->kind;
      char *st = t->stack;
      t->stack = NULL;
      release_scope(s, 1);
      fault_at(kind, msg, st ? st : strdup(""));
    }
  }
  release_scope(s, 0);
}

// The handle of `t` crosses to another thread (sent on a channel): from now
// on each `await` of it copies the result (`strata_task_shared`), as more
// than one thread may await it. The result, when some `await` may already
// hold it (`t` joined, with a result), for the caller to replace with its
// own copy now, under `strata_results_lock`; else NULL.
void *strata_task_share(void *h) {
  Task *t = task_of(h);
  pthread_mutex_lock(&t->run_of->lock);
  t->shared = 1;
  void *r = t->joined && !t->faulted && !t->cancelled_out ? &t->out : NULL;
  pthread_mutex_unlock(&t->run_of->lock);
  return r;
}

// Whether the handle of `t` crossed to another thread (`strata_task_share`).
_Bool strata_task_shared(void *h) {
  Task *t = task_of(h);
  pthread_mutex_lock(&t->run_of->lock);
  _Bool r = t->shared;
  pthread_mutex_unlock(&t->run_of->lock);
  return r;
}

// Held while a task's result is copied for an `await` after its handle
// crossed: more than one thread may await the same task, and one may be
// replacing the result (`strata_task_share`) while another copies it.
// Recursive: a result may hold a handle whose result is copied in turn.
#if defined(PTHREAD_RECURSIVE_MUTEX_INITIALIZER)
static pthread_mutex_t results_lock = PTHREAD_RECURSIVE_MUTEX_INITIALIZER;
#else
static pthread_mutex_t results_lock = PTHREAD_RECURSIVE_MUTEX_INITIALIZER_NP;
#endif
void strata_results_lock(void) { pthread_mutex_lock(&results_lock); }
void strata_results_unlock(void) { pthread_mutex_unlock(&results_lock); }

// The task's result, once it has finished; NULL if this task was cancelled
// while it waited (the compiled code then leaves: `cancel_point`).
void *strata_await(void *h) {
  Task *t = task_of(h);
  Run *r = t->run_of;
  pthread_mutex_lock(&r->lock);
  while (!t->done && !cancelled_now()) WAIT_ON(&t->waiters, "`await`", &r->lock);
  _Bool given_up = !t->done;
  pthread_mutex_unlock(&r->lock);
  if (given_up) return NULL;
  join(t);
  // inside a supervised task, a panic below it is its own: it leaves (cancelled)
  if (t->faulted && contained && contained->supervised) return NULL;
  if (t->faulted) {
    char *st = t->stack;
    t->stack = NULL;
    fault_at(t->kind, t->msg, st ? st : strdup(""));
  }
  return &t->out;
}

// ---- channels (`channel()`, `send`, `recv`, `close`, `select`) ----
//
// A channel holds what was sent (moved in as slots) until it is received
// (moved out). It has ended once every copy of its sender is closed: then
// `recv` gives the values left, then nothing.

// Queues `v`; its ticket, for `queued` and `withdraw`.
static int64_t push_item(Channel *c, int64_t v) {
  if (c->len == c->size) {
    int64_t size = c->size ? c->size * 2 : 4, *items = malloc((size_t)size * sizeof *items), *tickets = malloc((size_t)size * sizeof *tickets);
    if (!items || !tickets) strata_fault(6, str_c("out of memory"));
    for (int64_t i = 0; i < c->len; i++) {
      items[i] = c->items[(c->head + i) % c->size];
      tickets[i] = c->tickets[(c->head + i) % c->size];
    }
    free(c->items);
    free(c->tickets);
    c->items = items;
    c->tickets = tickets;
    c->head = 0;
    c->size = size;
  }
  int64_t at = (c->head + c->len++) % c->size;
  c->items[at] = v;
  c->tickets[at] = ++c->sent;
  return c->sent;
}

static int64_t pop_item(Channel *c) {
  int64_t v = c->items[c->head];
  c->head = (c->head + 1) % c->size;
  c->len--;
  return v;
}

// Where the value with `ticket` waits in `c`, -1 once it was taken.
static int64_t queued(Channel *c, int64_t ticket) {
  for (int64_t i = 0; i < c->len; i++)
    if (c->tickets[(c->head + i) % c->size] == ticket) return i;
  return -1;
}

// Takes back the value with `ticket`, still queued at `i` (`queued`): the
// values after it move up, in order.
static int64_t withdraw(Channel *c, int64_t i) {
  int64_t v = c->items[(c->head + i) % c->size];
  for (; i + 1 < c->len; i++) {
    c->items[(c->head + i) % c->size] = c->items[(c->head + i + 1) % c->size];
    c->tickets[(c->head + i) % c->size] = c->tickets[(c->head + i + 1) % c->size];
  }
  c->len--;
  return v;
}

// A new channel: its one end, held twice (its sender and its receiver),
// and a copy of its sender for this thread.
End *strata_channel_new(int64_t cap, void (*drop)(int64_t), End **rx) {
  if (cap < 0 && soft_fault(4, str_c("a channel's buffer can't be negative"))) return NULL;
  Channel *c = calloc(1, sizeof(Channel));
  if (!c) strata_fault(6, str_c("out of memory"));
  pthread_mutex_init(&c->lock, NULL);
  c->cap = cap;
  c->drop = drop;
  c->senders = 1;
  c->receivers = 1;
  c->ends = 2;
  c->holds = 1;
  hold_sender(c);
  End *e = strata_alloc(sizeof(End));
  e->c = c;
  e->closed = 0;
  e->sends = 1;
  End *r = strata_alloc(sizeof(End));
  r->c = c;
  r->closed = 0;
  r->sends = 0;
  *rx = r;
  return e;
}

// One holder of end `e` fewer. The last frees it; the channel's last end
// drops what is still in it. The channel is freed once no thread holds a
// copy of its sender either (`holds`).
void strata_channel_drop(End *e) {
  if (!strata_release(e)) return;
  Channel *c = e->c;
  _Bool receives = !e->sends;
  strata_free(e);
  int64_t *items = NULL, head = 0, len = 0, size = 0;
  pthread_mutex_lock(&c->lock);
  if (receives && --c->receivers == 0 && c->cap > 0) {
    // no one will take what is left: it goes, and senders give up
    items = c->items, head = c->head, len = c->len, size = c->size;
    c->items = NULL;
    free(c->tickets);
    c->tickets = NULL;
    c->head = c->len = c->size = 0;
  }
  if (receives && c->receivers == 0) wake_q(&c->sending);
  _Bool last = --c->ends == 0;
  if (last) c->holds++;
  pthread_mutex_unlock(&c->lock);
  if (c->drop)
    for (int64_t i = 0; i < len; i++) c->drop(items[(head + i) % size]);
  free(items);
  if (!last) return;
  if (c->drop)
    for (int64_t i = 0; i < c->len; i++) c->drop(c->items[(c->head + i) % c->size]);
  c->len = 0;
  pthread_mutex_lock(&c->lock);
  _Bool gone = unhold_channel(c);
  pthread_mutex_unlock(&c->lock);
  if (gone) free_channel(c);
}

// End `e` crossing to another thread (core.rt's `strata_cross_block` for
// the other blocks): `e` itself when it isn't counted or, with `own`, is
// held once (it moves); `e` frozen while freezing what crosses (the
// channel then never ends); else a new end of the same channel, held once,
// and `e` loses the caller's holder when `own`.
void *strata_cross_flat(void *p, _Bool own);
void *strata_heap_alloc(int64_t n);
_Bool strata_freezing(void);
End *strata_channel_cross(End *e, _Bool own) {
  int64_t v = *count_of(e);
  if (v <= 0 || (own && v == 1) || strata_freezing()) return strata_cross_flat(e, own);
  End *n = strata_heap_alloc(sizeof(End));
  n->c = e->c;
  n->closed = 0;
  n->sends = e->sends;
  pthread_mutex_lock(&n->c->lock);
  n->c->ends++;
  if (!n->sends) n->c->receivers++;
  pthread_mutex_unlock(&n->c->lock);
  if (own) *count_of(e) = v - 1;
  return n;
}

// Sends `v`: 1 once it is taken or has room, 0 (`Err(Closed)`, the value
// dropped) once no receiver is left. A cancelled send also gives 1: the
// compiled code leaves right after.
_Bool strata_channel_send(End *e, int64_t v) {
  Channel *c = e->c;
  pthread_mutex_lock(&c->lock);
  if (c->senders == 0 || (e->closed && !holds_sender(c))) {
    _Bool ended = c->senders == 0;
    pthread_mutex_unlock(&c->lock);
    if (c->drop) c->drop(v);
    soft_fault(4, str_c(ended ? "`send` on a channel that has ended (every copy of its sender was closed)" : "`send` after this task closed its copy of the sender"));
    return 1;
  }
  while (c->receivers > 0 && c->cap > 0 && c->len >= c->cap && !cancelled_now()) WAIT_CHAN(c, &c->sending, "`send` (the channel is full)");
  if (c->receivers == 0 || (c->cap > 0 && c->len >= c->cap)) {
    _Bool closed = c->receivers == 0;
    pthread_mutex_unlock(&c->lock);
    if (c->drop) c->drop(v);
    return !closed;
  }
  int64_t mine = push_item(c, v);
  wake_one(&c->receiving);
  // unbuffered: until a receiver took it; cancelled or with no receiver left before that, it is taken back
  int64_t at = c->cap == 0 ? queued(c, mine) : -1;
  while (at >= 0 && c->receivers > 0 && !cancelled_now()) {
    WAIT_CHAN(c, &c->sending, "`send` (no one has taken it)");
    at = queued(c, mine);
  }
  if (at >= 0) {
    _Bool closed = c->receivers == 0;
    withdraw(c, at);
    pthread_mutex_unlock(&c->lock);
    if (c->drop) c->drop(v);
    return !closed;
  }
  pthread_mutex_unlock(&c->lock);
  return 1;
}

// The next value (into `out`), or 0 once the channel has ended and is empty.
_Bool strata_channel_recv(End *e, int64_t *out) {
  Channel *c = e->c;
  pthread_mutex_lock(&c->lock);
  c->waiting++;
  wake_q(&c->sending);
  _Bool stop = 0;
  while (c->len == 0 && c->senders > 0 && !(stop = cancelled_now())) WAIT_CHAN(c, &c->receiving, "`recv`");
  c->waiting--;
  _Bool got = c->len > 0 && !stop;
  if (got) *out = pop_item(c);
  wake_q(&c->sending);
  if (c->len > 0) wake_one(&c->receiving);
  pthread_mutex_unlock(&c->lock);
  return got;
}

void strata_channel_close(End *e) {
  Channel *c = e->c;
  if (!unhold_sender(c)) {
    soft_fault(4, str_c("`close` of a sender this task doesn't hold, or has closed already"));
    return;
  }
  e->closed = 1;
  pthread_mutex_lock(&c->lock);
  c->senders--;
  _Bool gone = unhold_channel(c);
  wake_q(&c->receiving);
  pthread_mutex_unlock(&c->lock);
  if (gone) free_channel(c);
}

// ---- the clock (std.time) ----
//
// Monotonic time in nanoseconds. Waiting for it is a park with a deadline,
// so a cancellation wakes it and it gives up at once.

static int64_t mono_ns(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

// Wait until unparked or `deadline` (monotonic) has come, letting `locks` go meanwhile.
static void wait_until(int64_t deadline, pthread_mutex_t **locks, int nlocks) {
  if (deadline - mono_ns() <= 0) return;
  park(locks, nlocks, deadline);
}

int64_t strata_host_now(void) { return mono_ns(); }

// The wall clock: nanoseconds since 1970-01-01 UTC.
int64_t strata_host_wall_now(void) {
  struct timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

void strata_host_sleep(int64_t ns) {
  int64_t deadline = mono_ns() + ns;
  while (mono_ns() < deadline && !cancelled_now()) {
    timed_begin("`sleep`");
    wait_until(deadline, NULL, 0);
    wait_end();
  }
}

// ---- virtual time (std.time.VirtualClock) ----
//
// A run's own time (`Timeline`), at 0 when it starts (each test has its
// own), shared by its tasks: it moves by itself, to the nearest deadline
// waited on, when every thread of the run waits (`stuck`), which wakes the
// sleepers and the `select`s with one of its timers. The capability holds
// nothing: its methods find the run's time here. Read and moved under
// the run's lock; not counted (it lives as long as its run).

typedef struct Timeline {
  int64_t now;  // nanoseconds from the run's start
} Timeline;

Timeline *strata_virtual_timeline(void) {
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  if (!r->vtime) r->vtime = calloc(1, sizeof(Timeline));
  Timeline *t = r->vtime;
  pthread_mutex_unlock(&r->lock);
  return t;
}

int64_t strata_virtual_now(void) {
  Timeline *t = strata_virtual_timeline();
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  int64_t v = t->now;
  pthread_mutex_unlock(&r->lock);
  return v;
}

// Wait until the run's time has moved `ns` past now; a cancelled task stops at once.
void strata_virtual_sleep(int64_t ns) {
  Timeline *t = strata_virtual_timeline();
  Run *r = this_run();
  pthread_mutex_lock(&r->lock);
  int64_t deadline = t->now + ns;
  while (t->now < deadline && !cancelled_now()) {
    wait_begin_v("a `VirtualClock`'s `sleep`", t, deadline);
    park_on(&r->lock);
    wait_end();
  }
  pthread_mutex_unlock(&r->lock);
}

// What a `select` arm waits on: kind 0 `recv` (`ok` says whether a value
// came, into `slot`), 1 `send` (of `slot`; `ok` is 0 when no receiver was
// left, and the value was dropped), 2 `await` (a task), 3 a timer of
// the system clock (`clock.after(d)`: `slot` is its deadline, monotonic
// nanoseconds), 4 a timer of another clock (`slot` is 1 once that clock said
// its deadline has passed: the compiled code asks the clock, `strata_select`
// gives -2 when it should ask again), 5 a timer of a `VirtualClock` (`target`
// the run's `Timeline`, `slot` its deadline in that time: moving the time wakes it).
typedef struct {
  int64_t kind;
  void *target;
  int64_t slot, ok;
} SelectOp;

// Wait until one of `ops` can happen, do it, and say which. Arms are looked
// at from a different one each time (from this thread's numbers), so none
// is starved.
static int lock_order(const void *a, const void *b) {
  uintptr_t x = (uintptr_t)*(pthread_mutex_t *const *)a, y = (uintptr_t)*(pthread_mutex_t *const *)b;
  return x < y ? -1 : x > y;
}

// The locks a `select` holds: its channels' (by address), then the runs' of
// its tasks and its `VirtualClock`; how many.
static int select_locks(SelectOp *ops, int64_t n, pthread_mutex_t **locks) {
  int nc = 0, nl;
  for (int64_t i = 0; i < n; i++)
    if (ops[i].kind == 0 || ops[i].kind == 1) locks[nc++] = &chan_of(ops[i].target)->lock;
  qsort(locks, (size_t)nc, sizeof *locks, lock_order);
  nl = nc;
  for (int64_t i = 0; i < n; i++) {
    pthread_mutex_t *m = ops[i].kind == 2 ? &task_of(ops[i].target)->run_of->lock : ops[i].kind == 5 ? &this_run()->lock : NULL;
    if (m) locks[nl++] = m;
  }
  qsort(locks + nc, (size_t)(nl - nc), sizeof *locks, lock_order);
  int k = 0;
  for (int i = 0; i < nl; i++)
    if (k == 0 || locks[k - 1] != locks[i]) locks[k++] = locks[i];
  return k;
}

static void lock_all(pthread_mutex_t **locks, int n) {
  for (int i = 0; i < n; i++) pthread_mutex_lock(locks[i]);
}

static void unlock_all(pthread_mutex_t **locks, int n) {
  for (int i = n; i-- > 0;) pthread_mutex_unlock(locks[i]);
}

int64_t strata_select(SelectOp *ops, int64_t n) {
  WaitNode small[8], *nodes = n <= 8 ? small : malloc((size_t)n * sizeof(WaitNode));
  pthread_mutex_t *small_locks[8], **locks = n <= 8 ? small_locks : malloc((size_t)n * sizeof *locks);
  int nlocks = select_locks(ops, n, locks);
  lock_all(locks, nlocks);
  if (cancelled_now()) goto give_up;
  for (int64_t i = 0; i < n; i++)
    if (ops[i].kind == 1 && (chan_of(ops[i].target)->senders == 0 || (((End *)ops[i].target)->closed && !holds_sender(chan_of(ops[i].target))))) {
      _Bool ended = chan_of(ops[i].target)->senders == 0;
      unlock_all(locks, nlocks);
      if (locks != small_locks) free(locks);
      soft_fault(4, str_c(ended ? "`send` on a channel that has ended (every copy of its sender was closed)" : "`send` after this task closed its copy of the sender"));
      // (contained: nothing happened, as for a cancelled `select`)
      for (int64_t k = 0; k < n; k++) {
        if (ops[k].kind == 1 && chan_of(ops[k].target)->drop) chan_of(ops[k].target)->drop(ops[k].slot);
      }
      return -1;
    }
  RS->rng = RS->rng * 6364136223846793005ULL + 1442695040888963407ULL;
  int64_t start = (int64_t)((RS->rng >> 33) % (uint64_t)n);
  // the first of the system clock's deadlines; whether another clock's
  // timer needs asking again (then this wait is short)
  int64_t first = INT64_MAX;
  _Bool other_clocks = 0;
  for (int64_t i = 0; i < n; i++) {
    if (ops[i].kind == 3 && ops[i].slot < first) first = ops[i].slot;
    if (ops[i].kind == 4) other_clocks = 1;
  }
  for (int64_t i = 0; i < n; i++)
    if (ops[i].kind == 0) chan_of(ops[i].target)->waiting++;
  for (int64_t i = 0; i < n; i++) {
    nodes[i].q = NULL;
    if (ops[i].kind == 0 || ops[i].kind == 1) {
      if (ops[i].kind == 0) wake_q(&chan_of(ops[i].target)->sending);
      wq_add(ops[i].kind == 0 ? &chan_of(ops[i].target)->receiving : &chan_of(ops[i].target)->sending, &nodes[i]);
    } else if (ops[i].kind == 2) {
      wq_add(&task_of(ops[i].target)->waiters, &nodes[i]);
    }
  }
  int64_t chosen = -1;
  // an unbuffered send offered to a receiver (`pending`, its ticket): it is
  // the arm once taken, and is taken back if another arm goes first
  int64_t pending = -1, ticket = 0, unsent = -1;
  for (int64_t i = 0; i < n; i++)
    if (ops[i].kind == 1) ops[i].ok = 1;
  while (chosen < 0) {
    if (pending >= 0 && queued(chan_of(ops[pending].target), ticket) < 0) chosen = pending;
    else if (pending >= 0 && chan_of(ops[pending].target)->receivers == 0) {
      // offered, and no receiver is left to take it: taken back
      withdraw(chan_of(ops[pending].target), queued(chan_of(ops[pending].target), ticket));
      ops[pending].ok = 0;
      unsent = chosen = pending;
      pending = -1;
    }
    for (int64_t k = 0; k < n && chosen < 0; k++) {
      int64_t i = (start + k) % n;
      SelectOp *op = &ops[i];
      if (i == pending) continue;
      if (op->kind == 0) {
        Channel *c = chan_of(op->target);
        if (c->len > 0) {
          op->slot = pop_item(c);
          op->ok = 1;
          chosen = i;
        } else if (c->senders == 0) {
          op->ok = 0;
          chosen = i;
        }
      } else if (op->kind == 1) {
        Channel *c = chan_of(op->target);
        if (c->receivers == 0) {
          // no receiver is left: the arm, with `Err(NoReceiver)`, and its
          // value dropped once the locks are let go
          op->ok = 0;
          unsent = i;
          chosen = i;
        } else if (c->cap > 0 && c->len < c->cap) {
          push_item(c, op->slot);
          op->ok = 1;
          chosen = i;
        } else if (c->cap == 0 && pending < 0 && c->waiting > c->len) {
          pending = i;
          ticket = push_item(c, op->slot);
          wake_one(&c->receiving);
        }
      } else if (op->kind == 2) {
        if (task_of(op->target)->done) chosen = i;
      } else if (op->kind == 5) {
        if (((Timeline *)op->target)->now >= op->slot) chosen = i;
      } else if (op->kind == 3 ? mono_ns() >= op->slot : op->slot != 0) {
        chosen = i;
      }
    }
    if (chosen < 0) {
      if (cancelled_now()) break;
      if (other_clocks) {
        // another clock's time may have moved: wait a little, then let the
        // compiled code ask it again
        int64_t soon = mono_ns() + 1000000;
        timed_begin("`select`");
        wait_until(first < soon ? first : soon, locks, nlocks);
        wait_end();
        chosen = -2;
        break;
      }
      if (first == INT64_MAX) {
        // a `VirtualClock`'s timer: the nearest (its time may jump to it)
        Timeline *vt = NULL;
        int64_t vd = 0;
        for (int64_t i = 0; i < n; i++) {
          Timeline *tl = ops[i].target;
          if (ops[i].kind == 5 && (!vt || ops[i].slot - tl->now < vd - vt->now)) {
            vt = tl;
            vd = ops[i].slot;
          }
        }
        wait_begin_v("`select`", vt, vd);
        park(locks, nlocks, 0);
        wait_end();
      } else {
        timed_begin("`select`");
        wait_until(first, locks, nlocks);
        wait_end();
      }
    }
  }
  if (pending >= 0 && chosen != pending) {
    // taken while this thread waited, it was sent; else it is taken back
    Channel *c = chan_of(ops[pending].target);
    int64_t at = queued(c, ticket);
    if (at >= 0) withdraw(c, at);
    else chosen = pending;
  }
  for (int64_t i = 0; i < n; i++) {
    wq_remove(&nodes[i]);
    if (ops[i].kind == 0) chan_of(ops[i].target)->waiting--;
    if (ops[i].kind == 0) {
      wake_q(&chan_of(ops[i].target)->sending);
      if (chan_of(ops[i].target)->len > 0) wake_one(&chan_of(ops[i].target)->receiving);
    }
    if (ops[i].kind == 1) wake_one(&chan_of(ops[i].target)->receiving);
  }
  if (nodes != small) free(nodes);
  if (chosen >= 0 || chosen == -2) {
    unlock_all(locks, nlocks);
    if (locks != small_locks) free(locks);
    if (chosen >= 0 && chosen == unsent && chan_of(ops[chosen].target)->drop) chan_of(ops[chosen].target)->drop(ops[chosen].slot);
    return chosen;
  }
give_up:
  // cancelled while it waited: nothing happened; the values its sends held are dropped
  unlock_all(locks, nlocks);
  if (locks != small_locks) free(locks);
  if (nodes != small) free(nodes);
  for (int64_t i = 0; i < n; i++) {
    if (ops[i].kind == 1 && chan_of(ops[i].target)->drop) chan_of(ops[i].target)->drop(ops[i].slot);
  }
  return -1;
}

// The last thread of its run is about to wait (its count of contexts not
// waiting went to 0; taking the run's lock here): if every
// thread of the run waits and none of their waits ends by itself, a virtual
// clock moves to its nearest deadline (1: look again), or the run is
// deadlocked: a panic (the program ends; a test fails, its tasks stop).
static _Bool stuck_run(Run *r, Waiter *self);

// `stuck` for run `r`, `self` the waiter about to wait (NULL: a task of it
// just ended, so none is).
static _Bool stuck_run_held(Run *r, Waiter *self);
static _Bool stuck_run(Run *r, Waiter *self) {
  pthread_mutex_lock(&r->lock);
  _Bool s = stuck_run_held(r, self);
  pthread_mutex_unlock(&r->lock);
  return s;
}

static _Bool stuck_run_held(Run *r, Waiter *self) {
  Waiter *next = NULL;
  for (Waiter *w = r->first; w; w = w->next) {
    if (!__atomic_load_n(&w->parked, __ATOMIC_RELAXED) || w->timed) return 0;
    if (w != self && w->ctx && __atomic_load_n(&w->ctx->state, __ATOMIC_RELAXED) != CTX_PARKED) return 0;
    if (w->vt && (!next || w->vdeadline - w->vt->now < next->vdeadline - next->vt->now)) next = w;
  }
  if (next) {
    if (next->vdeadline > next->vt->now) next->vt->now = next->vdeadline;
    for (Waiter *w = r->first; w; w = w->next)
      if (w->vt == next->vt && w != self && w->ctx) unpark(w->ctx);
    return 1;
  }
  // what each task waits on, and where, and the copies of its channel's sender left
  size_t cap = 256, len = 0;
  char *m = malloc(cap);
  len = (size_t)snprintf(m, cap, "deadlock: every task is waiting, so none can go on:");
  for (Waiter *w = r->first; w; w = w->next) {
    char *st = w->frames ? stack_from(w->frames, w->counts, *w->runs) : strdup("");
    const char *o = w->origin ? w->origin : "";
    char copies[96] = "";
    if (w->chan) snprintf(copies, sizeof copies, " (its channel has %lld %s of its sender left)", (long long)w->chan->senders, w->chan->senders == 1 ? "copy" : "copies");
    size_t need = strlen(st) + strlen(o) + strlen(w->what) + strlen(copies) + 64;
    if (len + need >= cap) m = realloc(m, cap = (len + need) * 2);
    len += (size_t)sprintf(m + len, "%s %s waits in %s%s, at %s%s%s%s", w == r->first ? "" : ";", w->task ? "a task" : (r->test ? "the test" : "main"), w->what, copies,
                           o, *o ? " -> spawn" : "", *o && *st ? " -> " : "", *st ? st : (*o ? "" : "its start"));
    free(st);
  }
  if (r->test) {
    char seed[128];
    snprintf(seed, sizeof seed, " (schedule seed %llu: STRATA_SCHEDULE_SEED=%llu replays this order)", (unsigned long long)CUR->carrier->schedule_seed, (unsigned long long)CUR->carrier->schedule_seed);
    if (len + strlen(seed) + 1 >= cap) m = realloc(m, cap = len + strlen(seed) + 1);
    memcpy(m + len, seed, strlen(seed) + 1);
  }
  Str *msg = str_c(m);
  free(m);
  if (r->test) {
    // the test fails with it: its tasks stop, and so does its thread
    Contained *c = r->test;
    if (!c->panicked) {
      c->panicked = 1;
      c->kind = 4;
      c->msg = msg;
      c->stack = strdup("");
      __atomic_add_fetch(&strata_cancel_any, 1, __ATOMIC_RELAXED);
    }
    for (Waiter *w = r->first; w; w = w->next)
      if (w->task) cancel_task(w->task);
    for (Waiter *w = r->first; w; w = w->next)
      if (w != self && w->ctx) unpark(w->ctx);
    return 1;
  }
  pthread_mutex_unlock(&r->lock);
  RS->trap = NULL;
  fault_at(4 | 256, msg, NULL);
}

// After a fault caught by a trap: the tasks of every scope still open finish.
static void finish_open_scopes(void) {
  while (open_scopes) {
    TaskScope *s = open_scopes;
    for (Task *t = s->first; t; t = t->next) join(t);
    open_scopes = s->up;
    release_scope(s, 1);
  }
}

#endif  // STRATA_WASM
// ---- integers ----
//
// core.int (core/int.strata) replaces these when core.rt is linked in, as
// core.str does the strings and core.float the floats.
//
// An `Int` never overflows. One in [-2^62, 2^62) is itself, and any other
// is a big integer, a pointer kept in the 64-bit
// values outside that range: above it for positive ones, below for
// negative ones, so comparing a small and a big integer as 64-bit values
// is right. The generated code does small arithmetic itself and calls
// these when an operand or the result isn't small. Big integers are never
// freed (they are rare: a program that overflows).

#ifndef STRATA_CORE_RT
#define SMALL_MIN (-(INT64_C(1) << 62))
#define SMALL_MAX ((INT64_C(1) << 62) - 1)

// A number: sign (-1, 0, 1) and magnitude, 32-bit digits, least first.
typedef struct {
  int sign;
  int64_t n;
  uint32_t *d;
} Num;

// A big integer's object.
typedef struct {
  int64_t sign, n;
  uint32_t d[];
} Big;

static int is_big(int64_t v) { return v < SMALL_MIN || v > SMALL_MAX; }

static Big *big_at(int64_t v) {
  uint64_t k = v > 0 ? (uint64_t)v - ((uint64_t)1 << 62) : (uint64_t)(-(v + 1)) - ((uint64_t)1 << 62);
  return (Big *)(uintptr_t)(k << 3);
}

#ifndef STRATA_CORE_RT
// One holder more, or fewer, of a big integer (the generated code tests
// whether an `Int` is big before calling these).
void strata_int_dup(int64_t v) {
  if (is_big(v)) strata_dup(big_at(v));
}

void strata_int_drop(int64_t v) {
  if (is_big(v) && strata_release(big_at(v))) strata_free(big_at(v));
}

// A big integer frozen (code from a compiler that marked crossings shared).
void strata_int_share(int64_t v) {
  if (is_big(v)) strata_share(big_at(v));
}
#endif

static uint32_t *digits(int64_t n) {
  uint32_t *d = calloc((size_t)(n > 0 ? n : 1), 4);
  if (!d) {
    fputs("fault (Limit): out of memory\n", stderr);
    exit(101);
  }
  return d;
}

// `v` as a number (its digits are the caller's to free).
static Num num_of(int64_t v) {
  Num x;
  if (is_big(v)) {
    Big *b = big_at(v);
    x.sign = (int)b->sign, x.n = b->n, x.d = digits(b->n);
    memcpy(x.d, b->d, (size_t)b->n * 4);
    return x;
  }
  uint64_t m = v < 0 ? (uint64_t)0 - (uint64_t)v : (uint64_t)v;
  x.sign = v < 0 ? -1 : v > 0, x.d = digits(2), x.n = 0;
  if (m) x.d[x.n++] = (uint32_t)m;
  if (m >> 32) x.d[x.n++] = (uint32_t)(m >> 32);
  return x;
}

static void trim(Num *x) {
  while (x->n > 0 && x->d[x->n - 1] == 0) x->n--;
  if (x->n == 0) x->sign = 0;
}

// The `Int` of a number (which it frees): small, or a new big integer.
static int64_t int_of(Num x) {
  trim(&x);
  if (x.n <= 2) {
    uint64_t m = x.n ? x.d[0] | (x.n > 1 ? (uint64_t)x.d[1] << 32 : 0) : 0;
    if (m <= (uint64_t)SMALL_MAX + (x.sign < 0)) {
      free(x.d);
      return x.sign < 0 ? (int64_t)((uint64_t)0 - m) : (int64_t)m;
    }
  }
  // an object, counted as any other (strata_alloc's are 8-byte aligned)
  Big *b = strata_alloc((int64_t)(sizeof(Big) + (size_t)x.n * 4));
  b->sign = x.sign, b->n = x.n;
  memcpy(b->d, x.d, (size_t)x.n * 4);
  free(x.d);
  uint64_t k = (uint64_t)(uintptr_t)b >> 3;
  return x.sign > 0 ? (int64_t)(((uint64_t)1 << 62) + k) : -(int64_t)(((uint64_t)1 << 62) + k) - 1;
}

#ifndef STRATA_CORE_RT
static int mag_cmp(const uint32_t *a, int64_t an, const uint32_t *b, int64_t bn) {
  if (an != bn) return an < bn ? -1 : 1;
  for (int64_t i = an - 1; i >= 0; i--)
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  return 0;
}

static Num mag_add(Num a, Num b, int sign) {
  int64_t n = (a.n > b.n ? a.n : b.n) + 1;
  Num r = {sign, n, digits(n)};
  uint64_t c = 0;
  for (int64_t i = 0; i < n; i++) {
    c += (uint64_t)(i < a.n ? a.d[i] : 0) + (i < b.n ? b.d[i] : 0);
    r.d[i] = (uint32_t)c;
    c >>= 32;
  }
  return r;
}

// |a| - |b|, with |a| >= |b|.
static Num mag_sub(Num a, Num b, int sign) {
  Num r = {sign, a.n, digits(a.n)};
  int64_t borrow = 0;
  for (int64_t i = 0; i < a.n; i++) {
    int64_t t = (int64_t)a.d[i] - (i < b.n ? b.d[i] : 0) - borrow;
    borrow = t < 0;
    r.d[i] = (uint32_t)(t + (borrow ? (INT64_C(1) << 32) : 0));
  }
  return r;
}

static Num num_add(Num a, Num b) {
  if (a.sign == 0) return mag_add(b, (Num){0, 0, NULL}, b.sign);
  if (b.sign == 0) return mag_add(a, (Num){0, 0, NULL}, a.sign);
  if (a.sign == b.sign) return mag_add(a, b, a.sign);
  int c = mag_cmp(a.d, a.n, b.d, b.n);
  if (c == 0) return (Num){0, 0, digits(1)};
  return c > 0 ? mag_sub(a, b, a.sign) : mag_sub(b, a, b.sign);
}

static Num num_mul(Num a, Num b) {
  int64_t n = a.n + b.n;
  Num r = {a.sign * b.sign, n, digits(n)};
  for (int64_t i = 0; i < a.n; i++) {
    uint64_t c = 0;
    for (int64_t j = 0; j < b.n; j++) {
      c += (uint64_t)a.d[i] * b.d[j] + r.d[i + j];
      r.d[i + j] = (uint32_t)c;
      c >>= 32;
    }
    for (int64_t k = i + b.n; c; k++) {
      c += r.d[k];
      r.d[k] = (uint32_t)c;
      c >>= 32;
    }
  }
  return r;
}

// Truncated |a| / |b| and |a| % |b| (b is not zero), bit by bit.
static void mag_divmod(Num a, Num b, Num *q, Num *r) {
  uint32_t *qd = digits(a.n), *rd = digits(b.n + 1);
  int64_t rn = 0;
  for (int64_t i = a.n * 32 - 1; i >= 0; i--) {
    // r = 2r + bit i of a (r < 2|b| fits in b.n + 1 digits)
    uint32_t carry = (a.d[i / 32] >> (i % 32)) & 1;
    for (int64_t k = 0; k < rn; k++) {
      uint32_t top = rd[k] >> 31;
      rd[k] = rd[k] << 1 | carry;
      carry = top;
    }
    if (carry) rd[rn++] = carry;
    if (mag_cmp(rd, rn, b.d, b.n) >= 0) {
      int64_t borrow = 0;
      for (int64_t k = 0; k < rn; k++) {
        int64_t t = (int64_t)rd[k] - (k < b.n ? b.d[k] : 0) - borrow;
        borrow = t < 0;
        rd[k] = (uint32_t)(t + (borrow ? (INT64_C(1) << 32) : 0));
      }
      while (rn > 0 && rd[rn - 1] == 0) rn--;
      qd[i / 32] |= (uint32_t)1 << (i % 32);
    }
  }
  *q = (Num){1, a.n, qd};
  *r = (Num){1, rn, rd};
}

// Euclidean division: the remainder is never negative.
static void num_divmod(Num a, Num b, int64_t *qv, int64_t *rv) {
  Num q, r;
  mag_divmod(a, b, &q, &r);
  q.sign = a.sign * b.sign;
  r.sign = a.sign;
  trim(&q);
  trim(&r);
  if (r.sign < 0) {
    // q -= sign(b) (toward the Euclidean quotient), r += |b|
    Num one = {1, 1, digits(1)};
    one.d[0] = 1;
    one.sign = b.sign > 0 ? -1 : 1;
    Num q2 = num_add(q, one);
    Num bb = {1, b.n, b.d};
    Num r2 = num_add(r, bb);
    free(q.d), free(r.d), free(one.d);
    q = q2, r = r2;
  }
  *qv = int_of(q);
  *rv = int_of(r);
}

typedef enum { ADD, SUB, MUL } IntOp;

static int64_t int_op(int64_t a, int64_t b, IntOp op) {
  Num x = num_of(a), y = num_of(b);
  if (op == SUB) y.sign = -y.sign;
  Num r = op == MUL ? num_mul(x, y) : num_add(x, y);
  free(x.d), free(y.d);
  return int_of(r);
}

int64_t strata_int_add(int64_t a, int64_t b) { return int_op(a, b, ADD); }
int64_t strata_int_sub(int64_t a, int64_t b) { return int_op(a, b, SUB); }
int64_t strata_int_mul(int64_t a, int64_t b) { return int_op(a, b, MUL); }

// -1, 0 or 1.
int64_t strata_int_cmp(int64_t a, int64_t b) {
  if (!is_big(a) || !is_big(b)) return a < b ? -1 : a > b;
  Big *x = big_at(a), *y = big_at(b);
  if (x->sign != y->sign) return x->sign < y->sign ? -1 : 1;
  int c = mag_cmp(x->d, x->n, y->d, y->n);
  return x->sign < 0 ? -c : c;
}

_Bool strata_int_eq(int64_t a, int64_t b) { return a == b || (is_big(a) && is_big(b) && strata_int_cmp(a, b) == 0); }

int64_t strata_int_abs(int64_t a) {
  Num x = num_of(a);
  if (x.sign < 0) x.sign = 1;
  return int_of(x);
}

int64_t strata_int_from_i64(int64_t raw);

// `a / b` for a `b` that isn't 0: what `verify` proved (`no division by
// zero`), so the compiled code calls this without the check.
int64_t strata_div_nz(int64_t a, int64_t b) {
  if (!is_big(a) && !is_big(b)) {
    // Euclidean: the remainder is never negative
    int64_t q = a / b, r = a % b;
    if (r < 0) q = b > 0 ? q - 1 : q + 1;
    return strata_int_from_i64(q);  // (-2^62 / -1 is 2^62: a big integer)
  }
  Num x = num_of(a), y = num_of(b);
  int64_t q, r;
  num_divmod(x, y, &q, &r);
  free(x.d), free(y.d);
  strata_int_drop(r);
  return q;
}

int64_t strata_div(int64_t a, int64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  return strata_div_nz(a, b);
}

// `a % b` for a `b` that isn't 0 (see `strata_div_nz`).
int64_t strata_mod_nz(int64_t a, int64_t b) {
  if (!is_big(a) && !is_big(b)) {
    if (b == -1) return 0;
    int64_t r = a % b;
    if (r < 0) r = b > 0 ? r + b : r - b;
    return r;
  }
  Num x = num_of(a), y = num_of(b);
  int64_t q, r;
  num_divmod(x, y, &q, &r);
  free(x.d), free(y.d);
  strata_int_drop(q);
  return r;
}

int64_t strata_mod(int64_t a, int64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  return strata_mod_nz(a, b);
}
#endif

#ifndef STRATA_CORE_RT
// ---- bits: `&`, `|`, `^`, `<<`, `>>` ----
//
// On two's complement, infinitely sign-extended (as Python's integers): a
// number is written in `len` words, its sign repeated in the last.

static void to_twos(Num x, uint32_t *w, int64_t len) {
  memset(w, 0, (size_t)len * 4);
  memcpy(w, x.d, (size_t)x.n * 4);
  if (x.sign < 0) {
    uint64_t carry = 1;
    for (int64_t i = 0; i < len; i++) {
      uint64_t v = (uint64_t)(uint32_t)~w[i] + carry;
      w[i] = (uint32_t)v;
      carry = v >> 32;
    }
  }
}

// The number `w` holds (it takes `w`).
static Num from_twos(uint32_t *w, int64_t len) {
  Num x = {1, len, w};
  if (len > 0 && (w[len - 1] >> 31)) {
    uint64_t carry = 1;
    for (int64_t i = 0; i < len; i++) {
      uint64_t v = (uint64_t)(uint32_t)~w[i] + carry;
      w[i] = (uint32_t)v;
      carry = v >> 32;
    }
    x.sign = -1;
  }
  return x;
}

typedef enum { AND, OR, XOR } BitOp;

static int64_t bit_op(int64_t a, int64_t b, BitOp op) {
  if (!is_big(a) && !is_big(b)) return op == AND ? (a & b) : op == OR ? (a | b) : (a ^ b);
  Num x = num_of(a), y = num_of(b);
  int64_t len = (x.n > y.n ? x.n : y.n) + 1;
  uint32_t *u = digits(len), *v = digits(len);
  to_twos(x, u, len);
  to_twos(y, v, len);
  for (int64_t i = 0; i < len; i++) u[i] = op == AND ? (u[i] & v[i]) : op == OR ? (u[i] | v[i]) : (u[i] ^ v[i]);
  free(x.d), free(y.d), free(v);
  return int_of(from_twos(u, len));
}

int64_t strata_int_and(int64_t a, int64_t b) { return bit_op(a, b, AND); }
int64_t strata_int_or(int64_t a, int64_t b) { return bit_op(a, b, OR); }
int64_t strata_int_xor(int64_t a, int64_t b) { return bit_op(a, b, XOR); }

// The shift `n` as a count of bits; a negative one is a fault (-1 after a
// contained one).
static int64_t shift_of(int64_t n, const char *op) {
  if (n < 0 || (is_big(n) && big_at(n)->sign < 0)) {
    soft_fault(4, strata_concat_owned(str_c(op), str_c(" by a negative number of bits")));
    return -1;
  }
  return is_big(n) ? INT64_MAX : n;
}

// `a << n`: `a` times 2^n.
int64_t strata_shl(int64_t a, int64_t n) {
  int64_t k = shift_of(n, "`<<`");
  if (k < 0 || a == 0) return 0;
  if (k > ((int64_t)1 << 32) && soft_fault(6, str_c("`<<` by more than 2^32 bits"))) return 0;
  if (!is_big(a) && k < 62) {
    int64_t lim = (int64_t)1 << (62 - k);
    if (a > -lim && a < lim) return a * ((int64_t)1 << k);
  }
  Num x = num_of(a);
  int64_t words = k / 32, bits = k % 32, len = x.n + words + 1;
  uint32_t *d = digits(len);
  for (int64_t i = 0; i < x.n; i++) {
    uint64_t v = (uint64_t)x.d[i] << bits;
    d[i + words] |= (uint32_t)v;
    d[i + words + 1] |= (uint32_t)(v >> 32);
  }
  Num r = {x.sign, len, d};
  free(x.d);
  return int_of(r);
}

// `a >> n`: `a` divided by 2^n, rounded down (as `/` by a power of two).
int64_t strata_shr(int64_t a, int64_t n) {
  int64_t k = shift_of(n, "`>>`");
  if (!is_big(a)) return a >> (k > 63 ? 63 : k);
  Num x = num_of(a);
  int64_t words = k / 32, bits = k % 32;
  if (words >= x.n) {
    int neg = x.sign < 0;
    free(x.d);
    return neg ? -1 : 0;
  }
  // on the two's complement, so a negative number rounds down
  int64_t len = x.n + 1;
  uint32_t *w = digits(len);
  to_twos(x, w, len);
  uint32_t fill = (w[len - 1] >> 31) ? 0xffffffffu : 0;
  int64_t out = len - words;
  uint32_t *d = digits(out);
  for (int64_t i = 0; i < out; i++) {
    uint64_t lo = w[i + words], hi = i + words + 1 < len ? w[i + words + 1] : fill;
    d[i] = (uint32_t)(((hi << 32) | lo) >> bits);
  }
  free(x.d), free(w);
  return int_of(from_twos(d, out));
}

// A big integer's decimal digits: chunks of nine, least first, divided out.
static Str *big_show(int64_t v) {
  Num x = num_of(v);
  uint32_t *chunks = digits(x.n * 2 + 1);
  int64_t nc = 0;
  while (x.n > 0) {
    uint64_t rem = 0;
    for (int64_t i = x.n - 1; i >= 0; i--) {
      uint64_t cur = rem << 32 | x.d[i];
      x.d[i] = (uint32_t)(cur / 1000000000);
      rem = cur % 1000000000;
    }
    while (x.n > 0 && x.d[x.n - 1] == 0) x.n--;
    chunks[nc++] = (uint32_t)rem;
  }
  char *out = malloc((size_t)nc * 9 + 2), *p = out;
  if (v < 0) *p++ = '-';
  p += sprintf(p, "%u", nc ? chunks[nc - 1] : 0);
  for (int64_t i = nc - 2; i >= 0; i--) p += sprintf(p, "%09u", chunks[i]);
  Str *s = str_c(out);
  free(out), free(chunks), free(x.d);
  return s;
}

// The digits of an integer literal too large to be small.
int64_t strata_int_lit(Str *s) {
  Num x = {1, 0, digits(s->len / 9 + 2)};
  int neg = s->len > 0 && s->bytes[0] == '-';
  for (int64_t i = neg; i < s->len; i++) {
    uint64_t c = (uint64_t)(s->bytes[i] - '0');
    for (int64_t k = 0; k < x.n; k++) {
      c += (uint64_t)x.d[k] * 10;
      x.d[k] = (uint32_t)c;
      c >>= 32;
    }
    if (c) x.d[x.n++] = (uint32_t)c;
  }
  x.sign = x.n ? (neg ? -1 : 1) : 0;
  return int_of(x);
}
#endif

Str *strata_show_int(int64_t n);

// `float(n)`: the nearest Float, ties to even.
double strata_int_to_float(int64_t v) {
  if (!is_big(v)) return (double)v;
  Num x = num_of(v);
  // the top 64 bits, the rest folded into the lowest (sticky), then scaled
  int64_t bits = x.n * 32;
  while (bits > 0 && !((x.d[(bits - 1) / 32] >> ((bits - 1) % 32)) & 1)) bits--;
  uint64_t top = 0;
  int sticky = 0;
  for (int64_t i = bits - 1, k = 0; i >= 0; i--, k++) {
    int bit = (x.d[i / 32] >> (i % 32)) & 1;
    if (k < 64) top = top << 1 | (uint64_t)bit;
    else sticky |= bit;
  }
  int64_t shift = bits > 64 ? bits - 64 : 0;
  if (sticky) top |= 1;
  double d = ldexp((double)top, (int)shift);
  free(x.d);
  if (!isfinite(d)) {
    Str *m = strata_show_int(v);
    soft_fault(4, strata_concat_owned(m, str_c(" is too large for a Float")));
    return 0.0;
  }
  return x.sign < 0 ? -d : d;
}

// `a % b`: in [0, |b|). A tiny negative remainder plus |b| rounds to |b|
// itself: then the float just below it.
double strata_fmod(double a, double b) {
  double r = fmod(a, b);
  if (r < 0) {
    r += fabs(b);
    if (r >= fabs(b)) {
      double size = fabs(b);
      uint64_t bits;
      memcpy(&bits, &size, sizeof bits);
      bits--;
      memcpy(&r, &bits, sizeof r);
    }
  }
  return r;
}

#ifndef STRATA_CORE_RT
Str *strata_show_int(int64_t n) {
  if (is_big(n)) return big_show(n);
  char buf[32];
  return str_c((snprintf(buf, sizeof buf, "%lld", (long long)n), buf));
}

// A 64-bit integer as an `Int` (a big integer when it isn't small).
int64_t strata_int_from_i64(int64_t raw) {
  if (!is_big(raw)) return raw;
  uint64_t m = raw < 0 ? (uint64_t)0 - (uint64_t)raw : (uint64_t)raw;
  Num x = {raw < 0 ? -1 : 1, 0, digits(2)};
  x.d[x.n++] = (uint32_t)m;
  if (m >> 32) x.d[x.n++] = (uint32_t)(m >> 32);
  return int_of(x);
}
#endif
#else
// (core.int's, through core.rt: the integer functions, below too)
void strata_int_dup(int64_t v);
void strata_int_drop(int64_t v);
Str *strata_show_int(int64_t n);
int64_t strata_int_from_i64(int64_t raw);
#endif

// ---- sized integers (`I8` … `U64`) ----
//
// Compiled inline but for these: an operation is `Int`'s, then the result
// modulo 2^bits. The generated code passes a signed type's value sign-extended
// to 64 bits, an unsigned one's zero-extended, and truncates the result.

#ifndef STRATA_CORE_RT
// Euclidean `/` and `%` (the remainder is never negative), as `Int`'s.
int64_t strata_word_div(int64_t a, int64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  if (b == 0) return 0;
  if (b == -1) return (int64_t)((uint64_t)0 - (uint64_t)a);
  int64_t q = a / b, r = a % b;
  if (r < 0) q = b > 0 ? q - 1 : q + 1;
  return q;
}

int64_t strata_word_mod(int64_t a, int64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  if (b == 0 || b == -1) return 0;
  int64_t r = a % b;
  if (r < 0) r = b > 0 ? r + b : r - b;
  return r;
}

uint64_t strata_uword_div(uint64_t a, uint64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  return b == 0 ? 0 : a / b;
}

uint64_t strata_uword_mod(uint64_t a, uint64_t b) {
  if (b == 0 && soft_fault(4, str_c("division by zero"))) return 0;
  return b == 0 ? 0 : a % b;
}

// A shift of a signed type by a negative number of bits, as `Int`'s.
void strata_word_shift_fault(Str *op) {
  soft_fault(4, strata_concat_owned((strata_dup(op), op), str_c(" by a negative number of bits")));
}

int64_t strata_int_bits(int64_t v);

// `to_u32(n)` and the like: `n`'s low 64 bits, when `n` is in lo ..= hi
// (both `Int`s); else a fault naming the type.
int64_t strata_int_fit(int64_t n, int64_t lo, int64_t hi, Str *ty) {
  if (strata_int_cmp(lo, n) > 0 || strata_int_cmp(n, hi) > 0) {
    Str *m = strata_concat_owned(strata_concat_owned(strata_concat_owned(str_c("`"), strata_show_int(n)), str_c("` doesn't fit in `")), (strata_dup(ty), ty));
    soft_fault(4, strata_concat_owned(m, str_c("`")));
    return 0;
  }
  return strata_int_bits(n);
}
#endif

// ---- foreign calls (`extern c`) ----
//
// What the generated code converts a value with, on its way to C and back.

#ifndef STRATA_CORE_RT
// An `Int` as its low 64 bits: an `I64` or a `U64` (two's complement), which
// its refinement already keeps in range.
int64_t strata_int_bits(int64_t v) {
  if (!is_big(v)) return v;
  Big *b = big_at(v);
  uint64_t m = b->n ? b->d[0] | (b->n > 1 ? (uint64_t)b->d[1] << 32 : 0) : 0;
  return b->sign < 0 ? (int64_t)((uint64_t)0 - m) : (int64_t)m;
}

// A `uint64_t` from C as an `Int`.
int64_t strata_int_from_u64(uint64_t raw) {
  if (raw <= (uint64_t)SMALL_MAX) return (int64_t)raw;
  Num x = {1, 0, digits(2)};
  x.d[x.n++] = (uint32_t)raw;
  x.d[x.n++] = (uint32_t)(raw >> 32);
  return int_of(x);
}
#endif

// A `String` for C: a NUL-terminated copy (freed with `strata_cstr_free`
// after the call). C can't see past a NUL, so a string holding one is a fault.
char *strata_cstr(Str *s, Str *callee) {
  if (memchr(s->bytes, 0, (size_t)s->len)) {
    Str *m = strata_concat_owned(strata_concat_owned(str_c("a string passed to `"), (strata_dup(callee), callee)), str_c("` holds a NUL character, which C would read as its end"));
    soft_fault(4, m);
    char *e = malloc(1);  // (contained: the call is still made, then the code leaves)
    if (e) *e = 0;
    return e;
  }
  char *c = malloc((size_t)s->len + 1);
  if (!c) {
    fputs("fault (Limit): out of memory\n", stderr);
    exit(101);
  }
  memcpy(c, s->bytes, (size_t)s->len);
  c[s->len] = 0;
  return c;
}

// A `CString` for C: a copy with a NUL added. The caller proved it holds
// none (or checked it, where the proof is missing).
char *strata_cstr_copy(Str *s) {
  char *c = malloc((size_t)s->len + 1);
  if (!c) {
    fputs("fault (Limit): out of memory\n", stderr);
    exit(101);
  }
  memcpy(c, s->bytes, (size_t)s->len);
  c[s->len] = 0;
  return c;
}

void strata_cstr_free(char *c) { free(c); }

// How many bytes from the start of `b` (`n` bytes) are valid UTF-8: no
// overlong form, surrogate, or code point past U+10FFFF.
static size_t utf8_valid(const char *text, size_t n) {
  const unsigned char *b = (const unsigned char *)text;
  size_t i = 0;
  while (i < n) {
    unsigned c = b[i];
    if (c < 0x80) {
      i++;
      continue;
    }
    size_t k;
    unsigned lo = 0x80, hi = 0xBF;
    if (c >= 0xC2 && c <= 0xDF) k = 1;
    else if (c >= 0xE0 && c <= 0xEF) {
      k = 2;
      if (c == 0xE0) lo = 0xA0;
      if (c == 0xED) hi = 0x9F;
    } else if (c >= 0xF0 && c <= 0xF4) {
      k = 3;
      if (c == 0xF0) lo = 0x90;
      if (c == 0xF4) hi = 0x8F;
    } else return i;
    if (i + k >= n) return i;
    if (b[i + 1] < lo || b[i + 1] > hi) return i;
    for (size_t j = 2; j <= k; j++)
      if (b[i + j] < 0x80 || b[i + j] > 0xBF) return i;
    i += k + 1;
  }
  return n;
}

// C's text `text` (`n` bytes, a length C gives) as a string when it is UTF-8
// with no NUL; else "" with `*status` 1 (a NUL) or 2 (not UTF-8): for text
// whose bytes nothing checked, such as a database's.
const char *std_c_text(const char *text, int64_t n, int32_t *status) {
  *status = 0;
  if (!text || n < 0) return "";
  if (memchr(text, 0, (size_t)n)) *status = 1;
  else if (utf8_valid(text, (size_t)n) != (size_t)n) *status = 2;
  return *status ? "" : text;
}

// A string C returned, copied (C keeps its own); NULL, or text that isn't
// UTF-8, is a fault.
Str *strata_str_from_c(const char *c, Str *callee) {
  const char *why = !c ? "` returned NULL for a `String`" : NULL;
  size_t n = c ? strlen(c) : 0;
  if (c && utf8_valid(c, n) != n) why = "` returned text that isn't UTF-8 for a `String`";
  if (why) {
    Str *m = strata_concat_owned(strata_concat_owned(str_c("`"), (strata_dup(callee), callee)), str_c(why));
    soft_fault(4, m);
    return NO_STR;
  }
  return str_from(c, (int64_t)n);
}

// ---- generated values (`mock`) ----
//
// The generated code picks with these, from bounds the compiler read in the
// refinements. The numbers are a fixed sequence: splitmix64 from 7.

// (`rng`, the state, is defined above)


// The generators: core.gen's when core.rt is linked in (`STRATA_CORE_RT`),
// their state core.test's (`RS->rng`).
#ifndef STRATA_CORE_RT
static uint64_t next_random(void) {
  uint64_t z = (RS->rng += UINT64_C(0x9E3779B97F4A7C15));
  z = (z ^ (z >> 30)) * UINT64_C(0xBF58476D1CE4E5B9);
  z = (z ^ (z >> 27)) * UINT64_C(0x94D049BB133111EB);
  return z ^ (z >> 31);
}

// From `lo` to `hi`, both included (as 64-bit values).
int64_t strata_random(int64_t lo, int64_t hi) {
  if (hi <= lo) return lo;
  uint64_t span = (uint64_t)hi - (uint64_t)lo + 1;
  return span ? (int64_t)((uint64_t)lo + next_random() % span) : (int64_t)next_random();
}

double strata_random_unit(void) { return (double)(next_random() >> 11) * 0x1.0p-53; }

// One of `k` intervals (pairs, open ends already brought in), then its low
// end, its high end, 0, or anything in it (boundary values find bugs).
static int64_t pick_int(const int64_t *pairs, int64_t k) {
  if (k == 0) return 0;
  int64_t i = strata_random(0, k - 1), lo = pairs[2 * i], hi = pairs[2 * i + 1];
  switch (strata_random(0, 9)) {
  case 0:
    return lo;
  case 1:
    return hi;
  case 2:
    if (lo <= 0 && 0 <= hi) return 0;
    // fall through
  default:
    return strata_random(lo, hi);
  }
}

int64_t strata_gen_int(const int64_t *pairs, int64_t k) { return strata_int_from_i64(pick_int(pairs, k)); }

// A Float: a whole number from the intervals, and a fraction when the next
// integer is still allowed (`raw`, the intervals as the refinements say).
double strata_gen_float(const int64_t *pairs, int64_t k, const int64_t *raw, int64_t rk) {
  int64_t whole = pick_int(pairs, k);
  double frac = strata_random_unit();
  int inside = 0;
  for (int64_t i = 0; i < rk && whole < INT64_MAX; i++)
    if (raw[2 * i] <= whole + 1 && whole + 1 <= raw[2 * i + 1]) inside = 1;
  return inside ? (double)whole + frac : (double)whole;
}

int64_t strata_gen_len(const int64_t *pairs, int64_t k) {
  if (k == 0) return 0;
  int64_t i = strata_random(0, k - 1), lo = pairs[2 * i] > 0 ? pairs[2 * i] : 0, hi = pairs[2 * i + 1] > 0 ? pairs[2 * i + 1] : 0;
  return strata_random(lo, hi > lo ? hi : lo);
}

Str *strata_gen_string(int64_t n) {
  static const char CH[] = "abcdefghijklmnopqrstuvwxyz0123456789 _-";
  Str *s = str_alloc(n);
  for (int64_t i = 0; i < n; i++) s->bytes[i] = CH[strata_random(0, (int64_t)sizeof CH - 2)];
  return s;
}
#endif

_Noreturn void strata_overflow(void) {
  strata_fault(4, str_c("integer overflow"));
}

// Float show and parse are the C library's, with core.rt too: core.float's
// exact versions over big numbers give the same text but took about 15
// times as long (`snprintf` and `strtod` are correctly rounded).

// `snprintf` and `strtod` follow the locale's decimal point (`LC_NUMERIC`,
// which a C library may change with `setlocale`): only their digits are
// read, and `strtod` is given no point.

// The shortest decimal digits that read back as x (x is not 0): x is
// 0.DIGITS * 10^kk. Returns whether x is negative.
static int shortest(double x, char digits[32], int *kk) {
  // (x rounded to 15 digits, without its trailing zeros, is the shortest
  // that reads back, when one of 15 digits or fewer does: such a number is
  // within half a unit of the 15th digit of x; else 16 digits, else 17.
  // Not for a subnormal x, less precise: the fewest digits, one by one)
  char buf[64];
  if (fabs(x) < DBL_MIN) {
    for (int prec = 0; prec < 17; prec++) {
      snprintf(buf, sizeof buf, "%.*e", prec, x);
      if (strtod(buf, NULL) == x) break;
    }
  } else if (snprintf(buf, sizeof buf, "%.14e", x), strtod(buf, NULL) != x) {
    snprintf(buf, sizeof buf, "%.15e", x);
    if (strtod(buf, NULL) != x) snprintf(buf, sizeof buf, "%.16e", x);
  }
  // buf is [-]d[.ddd]e[+-]XX: split into its digits and exponent
  char *p = buf, *out = digits;
  int neg = *p == '-';
  if (neg) p++;
  while (*p != 'e') {
    if (*p >= '0' && *p <= '9') *out++ = *p;
    p++;
  }
  // (the trailing zeros: 1.00000000000000e+00 is 1)
  while (out > digits + 1 && out[-1] == '0') out--;
  *out = 0;
  *kk = atoi(p + 1) + 1;
  return neg;
}

// The shortest digits that read back the same, laid out as JSON writers
// do: 1.0, 0.1, 1e+21, 1.5e-7.
Str *strata_show_float(double x) {
  char digits[32];
  if (x == 0) return str_c(signbit(x) ? "-0.0" : "0.0");
  int kk;
  int neg = shortest(x, digits, &kk);
  int len = (int)strlen(digits);
  int k = kk - len;
  char res[128], *r = res;
  if (neg) *r++ = '-';
  if (k >= 0 && kk <= 16) {
    r += sprintf(r, "%s", digits);
    for (int i = 0; i < k; i++) *r++ = '0';
    r += sprintf(r, ".0");
  } else if (kk > 0 && kk <= 16) {
    r += sprintf(r, "%.*s.%s", kk, digits, digits + kk);
  } else if (kk > -5 && kk <= 0) {
    r += sprintf(r, "0.");
    for (int i = 0; i < -kk; i++) *r++ = '0';
    r += sprintf(r, "%s", digits);
  } else if (len == 1) {
    r += sprintf(r, "%se%+d", digits, kk - 1);
  } else {
    r += sprintf(r, "%c.%se%+d", digits[0], digits + 1, kk - 1);
  }
  return str_from(res, r - res);
}

#ifndef STRATA_CORE_RT
// A float in messages: shortest digits, never an exponent, no `.0` on whole
// numbers (1, 0.1, 1000000000000000000000).
static Str *show_float_plain(double x) {
  char digits[32], res[400], *r = res;
  if (x == 0) return str_c(signbit(x) ? "-0" : "0");
  int kk;
  if (shortest(x, digits, &kk)) *r++ = '-';
  int len = (int)strlen(digits);
  if (kk <= 0) {
    r += sprintf(r, "0.");
    for (int i = 0; i < -kk; i++) *r++ = '0';
    r += sprintf(r, "%s", digits);
  } else if (kk >= len) {
    r += sprintf(r, "%s", digits);
    for (int i = len; i < kk; i++) *r++ = '0';
  } else {
    r += sprintf(r, "%.*s.%s", kk, digits, digits + kk);
  }
  return str_from(res, r - res);
}

Str *strata_show_bool(_Bool b) { return str_c(b ? "true" : "false"); }

#ifndef STRATA_CORE_RT
// A string as `Debug` writes it: a Strata string literal, escaped as the
// printer escapes (\n, \t, \", and a backslash that would start one).
Str *strata_debug_str(Str *s) {
  Str *o = str_alloc(s->len * 2 + 2);
  char *p = o->bytes;
  *p++ = '"';
  for (int64_t i = 0; i < s->len; i++) {
    char c = s->bytes[i];
    char n = i + 1 < s->len ? s->bytes[i + 1] : 0;
    if (c == '\n') { *p++ = '\\'; *p++ = 'n'; }
    else if (c == '\t') { *p++ = '\\'; *p++ = 't'; }
    else if (c == '"') { *p++ = '\\'; *p++ = '"'; }
    else if (c == '\\' && (i + 1 == s->len || n == 'n' || n == 't' || n == '"' || n == '\\')) { *p++ = '\\'; *p++ = '\\'; }
    else *p++ = c;
  }
  *p++ = '"';
  o->len = p - o->bytes;
  return o;
}
#endif

// A float operation's result must be finite (no NaN or infinity).
double strata_finite(double r, double a, double b, Str *op) {
  if (isfinite(r)) return r;
  // (`op` is the caller's: not consumed)
  Str *head = strata_concat_owned(show_float_plain(a), str_c(" ")), *m = strata_concat(head, op);
  str_drop(head);
  m = strata_concat_owned(m, str_c(" "));
  soft_fault(4, strata_concat_owned(strata_concat_owned(m, show_float_plain(b)), str_c(" is not a finite number")));
  return 0.0;
}

// `floor`, `ceil`, `round` of `x` gave `r`, a whole number: as an Int
// (exactly, a big integer when it isn't small).
int64_t strata_float_to_int(double r, double x) {
  if (!isfinite(r) && soft_fault(4, strata_concat_owned(show_float_plain(x), str_c(" is not a whole number")))) return 0;
  if (r >= -4611686018427387904.0 && r < 4611686018427387904.0) return (int64_t)r;
  int e;
  double m = frexp(fabs(r), &e);  // |r| = m * 2^e, 0.5 <= m < 1
  uint64_t mant = (uint64_t)ldexp(m, 53);
  int shift = e - 53;
  int64_t n = (shift + 31) / 32 + 3;
  Num v = {r < 0 ? -1 : 1, n, digits(n)};
  for (int b = 0; b < 53; b++)
    if ((mant >> b) & 1) {
      int64_t at = b + shift;
      v.d[at / 32] |= (uint32_t)1 << (at % 32);
    }
  return int_of(v);
}

double strata_sqrt(double x) {
  if (x >= 0) return sqrt(x);
  soft_fault(4, strata_concat_owned(str_c("sqrt of negative number "), show_float_plain(x)));
  return 0.0;
}
#endif

// ---- lists ----
//
// Written in Strata in core.list (core/list.strata), which replaces these
// when core.rt is linked in (`STRATA_CORE_RT`); `buf_new` and `append` stay
// for the host functions' lists.
//
// A list is a header (its length, a buffer, and where in the buffer it starts),
// the buffer the elements as 64-bit slots. Lists never change: `push` writes
// in place only past the end of what every list sharing the buffer has used,
// so `out = push(out, x)` in a loop is amortized O(1). The generated code
// reads `len` and the elements directly, so codegen depends on this layout.
//
// Headers and buffers are counted objects: a header holds its buffer, and a
// buffer holds its elements up to `used`. These functions borrow the lists
// they are given; when the elements are counted objects (`counted`), each
// one copied into a new buffer is held once more. The generated code drops
// lists (it knows the elements' types).

typedef struct {
  int64_t cap, used;
  int64_t data[];
} Buf;

typedef struct {
  int64_t len;
  Buf *buf;
  int64_t off;
} List;

static Buf *buf_new(int64_t cap) {
  if (cap < 4) cap = 4;
  Buf *b = strata_alloc((int64_t)sizeof(Buf) + 8 * cap);
  b->cap = cap;
  b->used = 0;
  return b;
}

#ifndef STRATA_CORE_RT
List *strata_list_new(int64_t cap) {
  List *l = strata_alloc(sizeof(List));
  l->len = 0;
  l->buf = buf_new(cap);
  l->off = 0;
  return l;
}

void strata_int_dup(int64_t v);

// Hold what `n` copied slots hold: `kind` 0 nothing, 1 objects, 2 integers
// (the big ones are objects).
static void dup_slots(int64_t *xs, int64_t n, int64_t kind) {
  if (kind == 1)
    for (int64_t i = 0; i < n; i++) strata_dup((void *)(intptr_t)xs[i]);
  else if (kind == 2)
    for (int64_t i = 0; i < n; i++) strata_int_dup(xs[i]);
}

// `xs` with `x` after it (`x` is handed over).
List *strata_list_push(List *xs, int64_t x, int64_t counted) {
  Buf *b = xs->buf;
  int64_t end = xs->off + xs->len;
  List *l = strata_alloc(sizeof(List));
  if (end == b->used && end < b->cap && *count_of(b) != FROZEN) {
    // nothing else has used the slot after this list's end
    b->data[end] = x;
    b->used++;
    strata_dup(b);
    *l = (List){xs->len + 1, b, xs->off};
    return l;
  }
  Buf *n = buf_new(xs->len * 2 + 1);
  memcpy(n->data, b->data + xs->off, (size_t)xs->len * 8);
  dup_slots(n->data, xs->len, counted);
  n->data[xs->len] = x;
  n->used = xs->len + 1;
  *l = (List){xs->len + 1, n, 0};
  return l;
}

// Whether a list can be changed in place: its header and its buffer held
// once (by what is about to be replaced by the change), the buffer all its own.
_Bool strata_list_owned(List *xs) {
  return strata_unique(xs) && strata_unique(xs->buf) && xs->off == 0 && xs->len == xs->buf->used;
}

// In an owned list (`strata_list_owned`): element `i` replaced by `x` (held
// already); the old one returned, for the caller to drop.
int64_t strata_list_put(List *xs, int64_t i, int64_t x) {
  int64_t old = xs->buf->data[i];
  xs->buf->data[i] = x;
  return old;
}

// In an owned list: `x` (held already) inserted before element `i`.
void strata_list_insert(List *xs, int64_t i, int64_t x) {
  Buf *b = xs->buf;
  if (b->used == b->cap) {
    Buf *n = buf_new(b->cap * 2 + 1);
    memcpy(n->data, b->data, (size_t)b->used * 8);
    n->used = b->used;
    strata_free(b);
    xs->buf = b = n;
  }
  memmove(b->data + i + 1, b->data + i, (size_t)(b->used - i) * 8);
  b->data[i] = x;
  b->used++;
  xs->len++;
}

// In an owned list: element `i` taken out (the rest moved down) and
// returned, for the caller to drop.
int64_t strata_list_remove_at(List *xs, int64_t i) {
  Buf *b = xs->buf;
  int64_t old = b->data[i];
  memmove(b->data + i, b->data + i + 1, (size_t)(b->used - i - 1) * 8);
  b->used--;
  xs->len--;
  return old;
}

// Whether `x = push(x, e)` may push onto `xs` in place: it is owned.
_Bool strata_list_pushable(List *xs) { return strata_list_owned(xs); }

// Whether a list known to be owned may be pushed onto in place: always,
// since these lists have no arenas.
_Bool strata_list_arena_pushable(List *xs) { (void)xs; return 1; }

// In an owned list: `x` (handed over) after its elements, its header kept.
void strata_list_push_owned(List *xs, int64_t x) { strata_list_insert(xs, xs->len, x); }
#else
// (core.rt's: the list functions, below too; `append` is the host
// functions')
List *strata_list_new(int64_t cap);
List *strata_list_push(List *xs, int64_t x, int64_t counted);
#endif

// Add `x` to a list nothing else holds yet (one the runtime is making).
static List *append(List *l, int64_t x) {
  Buf *b = l->buf;
  if (b->used == b->cap) {
    Buf *n = buf_new(b->cap * 2);
    memcpy(n->data, b->data, (size_t)b->used * 8);
    n->used = b->used;
    strata_free(b);
    l->buf = b = n;
  }
  b->data[b->used++] = x;
  l->len++;
  return l;
}

// ---- dictionaries and sets ----
//
// A `Dict[K, V]` or a `Set[A]` is a hash table: a block { tag 0, entries,
// index } laid out as the tuple `(List[E], List[Int])` the generated code
// takes it for (so it is held, dropped and copied as one), E a dict's
// `(K, V)` pairs or a set's elements. A new entry goes after the others
// and a removal moves the last entry into the gap (so a removal is O(1)),
// so `for`, `len`, `items` and showing one are the entries list's; that
// order is the table's, not the language's (nothing should assume one),
// and the same whether a table was changed in place or copied. A table
// copied to be changed (`insert`, `remove` on a table held elsewhere) is
// the new table's alone (its entries, index and their buffers held once),
// so the changes after it are in place. The index is open addressing
// with linear probing over a power of two of slots, at most half of them
// used: a used slot holds `tag << 32 | (entry + 1)`, the tag 30 bits of the
// key's hash (most other keys of the slot are told apart without comparing
// them), 0 an empty one. A table of up to TBL_SMALL entries has no index
// (the shared empty list) and is searched in order. Keys are hashed and
// compared by functions the generated code passes, on 64-bit slots: the
// key type's structural hash and its order (`cmp`, 0 for equal keys).
// Hashing is deterministic (no seed), so a program does the same on every
// run. These functions borrow the tables and values they are given; a new
// table holds its entries (`kind`, as the list functions': 0 nothing to
// hold, 1 objects, 2 integers).

typedef int64_t (*TblHash)(int64_t);
typedef int64_t (*TblCmp)(int64_t, int64_t);

typedef struct {
  int64_t tag;
  List *es, *idx;
} Tbl;

#define TBL_SMALL 8

// The shared empty list and table: a count of 0, never counted nor freed.
static struct {
  int64_t count, cap, used;
} tbl_no_buf = {0, 0, 0};
static struct {
  int64_t count, len;
  void *buf;
  int64_t off;
} tbl_no_list = {0, 0, &tbl_no_buf.cap, 0};
static struct {
  int64_t count, tag;
  void *es, *idx;
} tbl_none = {0, 0, &tbl_no_list.len, &tbl_no_list.len};
#define NO_LIST ((List *)&tbl_no_list.len)

static int64_t *tbl_data(List *l) { return l->buf->data + l->off; }

static int64_t tbl_key(int64_t e, int64_t dict) { return dict ? ((int64_t *)(intptr_t)e)[1] : e; }

// A hash spread over all 64 bits (the low ones pick the slot, the high ones
// are the tag).
static uint64_t tbl_mix(int64_t h) {
  uint64_t m = (uint64_t)h;
  m ^= m >> 33;
  m *= 0xff51afd7ed558ccdull;
  m ^= m >> 33;
  m *= 0xc4ceb9fe1a85ec53ull;
  m ^= m >> 33;
  return m;
}

static int64_t tbl_tag(uint64_t m) { return (int64_t)((m >> 32) & 0x3FFFFFFF); }

// The number of slots for `n` entries.
static int64_t tbl_cap(int64_t n) {
  int64_t c = 16;
  while (c < 2 * n) c *= 2;
  return c;
}

static void tbl_hold(int64_t *xs, int64_t n, int64_t kind) {
  if (kind == 1)
    for (int64_t i = 0; i < n; i++) strata_dup((void *)(intptr_t)xs[i]);
  else if (kind == 2)
    for (int64_t i = 0; i < n; i++) strata_int_dup(xs[i]);
}

// A used slot for entry `e` under `tag`. An entry number takes 32 bits: a
// table of more entries is a fault.
static int64_t tbl_used_slot(int64_t tag, int64_t e) {
  if (e + 1 > (int64_t)0xFFFFFFFF) strata_fault(6, str_c("a set or a dict holds at most 2^32 - 2 entries"));
  return tag << 32 | (e + 1);
}

// Entry `e`, of mixed hash `m`, in the first free slot from its own.
static void tbl_place(int64_t *s, int64_t cap, uint64_t m, int64_t e) {
  uint64_t i = m & (uint64_t)(cap - 1);
  while (s[i]) i = (i + 1) & (uint64_t)(cap - 1);
  s[i] = tbl_used_slot(tbl_tag(m), e);
}

static List *tbl_slots(int64_t cap) {
  List *l = strata_list_new(cap);
  memset(l->buf->data, 0, (size_t)cap * 8);
  l->buf->used = l->len = cap;
  return l;
}

// A new index of the `n` entries `d` (distinct keys), or none for a small
// table.
static List *tbl_index(int64_t *d, int64_t n, TblHash h, int64_t dict) {
  if (n <= TBL_SMALL) return NO_LIST;
  int64_t cap = tbl_cap(n);
  List *l = tbl_slots(cap);
  for (int64_t e = 0; e < n; e++) tbl_place(l->buf->data, cap, tbl_mix(h(tbl_key(d[e], dict))), e);
  return l;
}

// Where key `k` is among the `n` entries `d` indexed by `idx`, or -1.
static int64_t tbl_search(int64_t *d, int64_t n, List *idx, int64_t k, TblHash h, TblCmp c, int64_t dict) {
  if (idx->len == 0) {
    for (int64_t e = 0; e < n; e++)
      if (c(tbl_key(d[e], dict), k) == 0) return e;
    return -1;
  }
  int64_t cap = idx->len, *s = tbl_data(idx);
  uint64_t m = tbl_mix(h(k));
  int64_t tag = tbl_tag(m);
  for (uint64_t i = m & (uint64_t)(cap - 1);; i = (i + 1) & (uint64_t)(cap - 1)) {
    int64_t v = s[i];
    if (!v) return -1;
    if (v >> 32 == tag) {
      int64_t e = (v & 0xFFFFFFFF) - 1;
      if (c(tbl_key(d[e], dict), k) == 0) return e;
    }
  }
}

// A copy of an index, its own (none stays none).
static List *tbl_index_copy(List *idx) {
  if (idx->len == 0) return NO_LIST;
  List *l = tbl_slots(idx->len);
  memcpy(l->buf->data, tbl_data(idx), (size_t)idx->len * 8);
  return l;
}

// The slot of `s` (`cap` of them) that holds entry `e`, whose key's mixed
// hash is `m`.
static uint64_t tbl_slot_of(int64_t *s, int64_t cap, uint64_t m, int64_t e) {
  uint64_t i = m & (uint64_t)(cap - 1);
  while ((s[i] & 0xFFFFFFFF) != e + 1) i = (i + 1) & (uint64_t)(cap - 1);
  return i;
}

// Slot `i` emptied, the slots after it in its run moved back where a search
// still finds them (linear probing's deletion, no tombstones); `d` the
// entries, for their keys' home slots.
static void tbl_unplace(int64_t *s, int64_t cap, uint64_t i, int64_t *d, TblHash h, int64_t dict) {
  uint64_t mask = (uint64_t)(cap - 1), j = i;
  for (;;) {
    j = (j + 1) & mask;
    if (!s[j]) break;
    uint64_t home = tbl_mix(h(tbl_key(d[(s[j] & 0xFFFFFFFF) - 1], dict))) & mask;
    // (s[j] may move to i when its home isn't cyclically in (i, j])
    if (i < j ? home <= i || home > j : home <= i && home > j) {
      s[i] = s[j];
      i = j;
    }
  }
  s[i] = 0;
}

static Tbl *tbl_new(List *es, List *idx) {
  Tbl *t = strata_alloc(sizeof(Tbl));
  *t = (Tbl){0, es, idx};
  return t;
}

// The empty table (shared).
Tbl *strata_tbl_empty(void) { return (Tbl *)&tbl_none.tag; }

// Where key `k` is in `t` (its entry's index), or -1.
int64_t strata_tbl_find(Tbl *t, int64_t k, TblHash h, TblCmp c, int64_t dict) {
  return tbl_search(tbl_data(t->es), t->es->len, t->idx, k, h, c, dict);
}

// A table of the `n` entries `d`, in order, a key once: a set keeps the
// first of equal elements, a dict the last pair of a key, where the key
// first came.
static Tbl *tbl_of(int64_t *d, int64_t n, TblHash h, TblCmp c, int64_t dict, int64_t kind) {
  if (n == 0) return strata_tbl_empty();
  int64_t *pos = malloc((size_t)n * 8), m = 0, cap = 0, *s = NULL;
  if (n <= TBL_SMALL) {
    for (int64_t i = 0; i < n; i++) {
      int64_t k = tbl_key(d[i], dict), j = -1;
      for (int64_t e = 0; e < m && j < 0; e++)
        if (c(tbl_key(d[pos[e]], dict), k) == 0) j = e;
      if (j < 0) pos[m++] = i;
      else if (dict) pos[j] = i;
    }
  } else {
    cap = tbl_cap(n);
    s = calloc((size_t)cap, 8);
    for (int64_t i = 0; i < n; i++) {
      int64_t k = tbl_key(d[i], dict);
      uint64_t mm = tbl_mix(h(k));
      int64_t tag = tbl_tag(mm);
      for (uint64_t at = mm & (uint64_t)(cap - 1);; at = (at + 1) & (uint64_t)(cap - 1)) {
        int64_t v = s[at];
        if (!v) {
          s[at] = tbl_used_slot(tag, m);
          pos[m++] = i;
          break;
        }
        if (v >> 32 == tag) {
          int64_t e = (v & 0xFFFFFFFF) - 1;
          if (c(tbl_key(d[pos[e]], dict), k) == 0) {
            if (dict) pos[e] = i;
            break;
          }
        }
      }
    }
  }
  List *es = strata_list_new(m);
  int64_t *o = es->buf->data;
  for (int64_t e = 0; e < m; e++) o[e] = d[pos[e]];
  es->buf->used = es->len = m;
  tbl_hold(o, m, kind);
  free(pos);
  List *idx;
  if (m <= TBL_SMALL) idx = NO_LIST;
  else if (tbl_cap(m) == cap) {
    idx = tbl_slots(cap);
    memcpy(idx->buf->data, s, (size_t)cap * 8);
  } else idx = tbl_index(o, m, h, dict);
  free(s);
  return tbl_new(es, idx);
}

// `set(xs)`, `dict(pairs)`.
Tbl *strata_tbl_from(List *xs, TblHash h, TblCmp c, int64_t dict, int64_t kind) {
  return tbl_of(tbl_data(xs), xs->len, h, c, dict, kind);
}

// `insert`: `x` (an element, a dict's pair) in place of the entry of its key,
// else after the others; a set keeps an element it has.
Tbl *strata_tbl_insert(Tbl *t, int64_t x, TblHash h, TblCmp c, int64_t dict, int64_t kind) {
  int64_t n = t->es->len, *d = tbl_data(t->es), k = tbl_key(x, dict);
  int64_t e = tbl_search(d, n, t->idx, k, h, c, dict);
  if (e >= 0 && !dict) {
    strata_dup(t);
    return t;
  }
  if (e >= 0) {
    List *es = strata_list_new(n);
    memcpy(es->buf->data, d, (size_t)n * 8);
    es->buf->data[e] = x;
    es->buf->used = es->len = n;
    tbl_hold(es->buf->data, n, kind);
    return tbl_new(es, tbl_index_copy(t->idx));
  }
  // a copy of the entries with room to grow, instead of `t`'s buffer
  // extended, so the new table is its own and later changes are in place
  tbl_hold(&x, 1, kind);
  List *es = strata_list_new(2 * (n + 1)), *idx;
  memcpy(es->buf->data, d, (size_t)n * 8);
  es->buf->data[n] = x;
  es->buf->used = es->len = n + 1;
  tbl_hold(es->buf->data, n, kind);
  if (n + 1 <= TBL_SMALL) idx = NO_LIST;
  else if (t->idx->len == 0 || 2 * (n + 1) > t->idx->len) idx = tbl_index(tbl_data(es), n + 1, h, dict);
  else {
    int64_t cap = t->idx->len;
    idx = tbl_slots(cap);
    memcpy(idx->buf->data, tbl_data(t->idx), (size_t)cap * 8);
    tbl_place(idx->buf->data, cap, tbl_mix(h(k)), n);
  }
  return tbl_new(es, idx);
}

// `remove`: the entry of key `k` taken out, the last one in its place (as
// `strata_tbl_remove_at` does in place).
Tbl *strata_tbl_remove(Tbl *t, int64_t k, TblHash h, TblCmp c, int64_t dict, int64_t kind) {
  int64_t n = t->es->len, *d = tbl_data(t->es);
  int64_t e = tbl_search(d, n, t->idx, k, h, c, dict);
  if (e < 0) {
    strata_dup(t);
    return t;
  }
  if (n == 1) return strata_tbl_empty();
  List *es = strata_list_new(n - 1);
  memcpy(es->buf->data, d, (size_t)(n - 1) * 8);
  if (e < n - 1) es->buf->data[e] = d[n - 1];
  es->buf->used = es->len = n - 1;
  tbl_hold(es->buf->data, n - 1, kind);
  return tbl_new(es, tbl_index(es->buf->data, n - 1, h, dict));
}

// A set's `union` (0: `a`'s elements, then those of `b` not in `a`),
// `intersection` (1) or `difference` (2: `a`'s not in `b`).
Tbl *strata_tbl_combine(Tbl *a, Tbl *b, int64_t op, TblHash h, TblCmp c, int64_t kind) {
  int64_t na = a->es->len, nb = b->es->len, *da = tbl_data(a->es), *db = tbl_data(b->es);
  int64_t *d = malloc((size_t)(na + nb + 1) * 8), n = 0;
  if (op == 0) {
    memcpy(d, da, (size_t)na * 8);
    n = na;
    for (int64_t i = 0; i < nb; i++)
      if (tbl_search(da, na, a->idx, db[i], h, c, 0) < 0) d[n++] = db[i];
  } else
    for (int64_t i = 0; i < na; i++)
      if ((tbl_search(db, nb, b->idx, da[i], h, c, 0) >= 0) == (op == 1)) d[n++] = da[i];
  Tbl *t = tbl_of(d, n, h, c, 0, kind);
  free(d);
  return t;
}

// A table of entries `es` (a dict's pairs, `t`'s keys in `t`'s order: its
// `map_values`), sharing `t`'s index.
Tbl *strata_tbl_with_entries(List *es, Tbl *t) {
  strata_dup(es);
  strata_dup(t->idx);
  return tbl_new(es, t->idx);
}

// Whether a table can be changed in place: it, its entries and its index
// (if any) held once, their buffers all their own.
_Bool strata_tbl_owned(Tbl *t) {
  List *es = t->es, *idx = t->idx;
  return strata_unique(t) && strata_unique(es) && strata_unique(es->buf) && es->off == 0 && es->len == es->buf->used &&
         (idx->len == 0 || (strata_unique(idx) && strata_unique(idx->buf) && idx->off == 0));
}

static void tbl_free_index(List *idx) {
  if (idx->len == 0) return;
  strata_free(idx->buf);
  strata_free(idx);
}

// In an owned table: `x` (held already), whose key it hasn't, after the
// entries.
void strata_tbl_add(Tbl *t, int64_t x, TblHash h, int64_t dict) {
  int64_t n = t->es->len;
  append(t->es, x);
  if (n + 1 <= TBL_SMALL) return;
  List *idx = t->idx;
  if (idx->len == 0 || 2 * (n + 1) > idx->len) {
    t->idx = tbl_index(tbl_data(t->es), n + 1, h, dict);
    tbl_free_index(idx);
  } else tbl_place(tbl_data(idx), idx->len, tbl_mix(h(tbl_key(x, dict))), n);
}

// In an owned table: entry `e` taken out, the last entry moved into its
// place (O(1): its slot emptied, the last entry's slot renumbered), and
// returned for the caller to drop.
int64_t strata_tbl_remove_at(Tbl *t, int64_t e, TblHash h, int64_t dict) {
  List *es = t->es;
  Buf *b = es->buf;
  int64_t last = es->len - 1, old = b->data[e];
  List *idx = t->idx;
  if (idx->len != 0) {
    if (last <= TBL_SMALL) {
      t->idx = NO_LIST;
      tbl_free_index(idx);
    } else {
      int64_t cap = idx->len, *s = tbl_data(idx);
      tbl_unplace(s, cap, tbl_slot_of(s, cap, tbl_mix(h(tbl_key(old, dict))), e), b->data, h, dict);
      if (e != last) {
        uint64_t j = tbl_slot_of(s, cap, tbl_mix(h(tbl_key(b->data[last], dict))), last);
        s[j] = (s[j] & ~(int64_t)0xFFFFFFFF) | (e + 1);
      }
    }
  }
  b->data[e] = b->data[last];
  b->used--;
  es->len--;
  return old;
}

// `a == b`: the same keys, and equal entries (`eq`, of entries) for each.
_Bool strata_tbl_eq(Tbl *a, Tbl *b, TblHash h, TblCmp c, TblCmp eq, int64_t dict) {
  if (a == b) return 1;
  int64_t n = a->es->len, *da = tbl_data(a->es), *db = tbl_data(b->es);
  if (n != b->es->len) return 0;
  for (int64_t i = 0; i < n; i++) {
    int64_t e = tbl_search(db, n, b->idx, tbl_key(da[i], dict), h, c, dict);
    if (e < 0 || !eq(da[i], db[e])) return 0;
  }
  return 1;
}

// `xs` (n of them) sorted by `c`, using `tmp` (merge sort).
static void tbl_sort(int64_t *xs, int64_t *tmp, int64_t n, TblCmp c) {
  if (n < 2) return;
  int64_t h = n / 2;
  tbl_sort(xs, tmp, h, c);
  tbl_sort(xs + h, tmp, n - h, c);
  int64_t i = 0, j = h, k = 0;
  while (i < h && j < n) tmp[k++] = c(xs[j], xs[i]) < 0 ? xs[j++] : xs[i++];
  while (i < h) tmp[k++] = xs[i++];
  while (j < n) tmp[k++] = xs[j++];
  memcpy(xs, tmp, (size_t)n * 8);
}

// The order of two tables: their entries sorted (`c`, of entries), then
// compared as lists are.
int64_t strata_tbl_cmp(Tbl *a, Tbl *b, TblCmp c) {
  int64_t na = a->es->len, nb = b->es->len;
  int64_t *x = malloc((size_t)(na + nb + 1) * 8), *tmp = malloc((size_t)(na > nb ? na : nb) * 8 + 8);
  int64_t *y = x + na;
  memcpy(x, tbl_data(a->es), (size_t)na * 8);
  memcpy(y, tbl_data(b->es), (size_t)nb * 8);
  tbl_sort(x, tmp, na, c);
  tbl_sort(y, tmp, nb, c);
  int64_t r = 0;
  for (int64_t i = 0; i < na && i < nb && r == 0; i++) r = c(x[i], y[i]);
  if (r == 0) r = na < nb ? -1 : na > nb;
  free(x);
  free(tmp);
  return r;
}

// A table's hash: its entries' (`eh`), in any order.
int64_t strata_tbl_hash(Tbl *t, TblHash eh) {
  uint64_t s = 0;
  int64_t *d = tbl_data(t->es);
  for (int64_t i = 0; i < t->es->len; i++) s += tbl_mix(eh(d[i]));
  return (int64_t)s;
}

// A list's hash: its elements' (`eh`), in order.
int64_t strata_list_hash(List *l, TblHash eh) {
  uint64_t s = (uint64_t)l->len;
  int64_t *d = tbl_data(l);
  for (int64_t i = 0; i < l->len; i++) s = (s * 1099511628211ull) ^ (uint64_t)eh(d[i]);
  return (int64_t)s;
}

// An `Int`'s hash: a small one is itself; a big one (outside [-2^62, 2^62))
// hashes its sign and digits (its block: sign, count, 32-bit digits, least
// first, with no leading zero digit).
int64_t strata_int_hash(int64_t v) {
  const int64_t base = INT64_C(1) << 62;
  if (v >= -base && v < base) return v;
  uint64_t k = v > 0 ? (uint64_t)v - (uint64_t)base : (uint64_t)(-(v + 1)) - (uint64_t)base;
  const int64_t *b = (const int64_t *)(uintptr_t)(k << 3);
  const uint32_t *d = (const uint32_t *)(b + 2);
  uint64_t h = 0x9E3779B97F4A7C15ull ^ (uint64_t)b[0];
  for (int64_t i = 0; i < b[1]; i++) {
    h = (h ^ d[i]) * 0xbf58476d1ce4e5b9ull;
    h ^= h >> 31;
  }
  return (int64_t)h;
}

// A string's hash, from its bytes, 8 at a time.
int64_t strata_str_hash(Str *s) {
  uint64_t h = 0x9E3779B97F4A7C15ull ^ (uint64_t)s->len;
  const char *p = s->bytes;
  int64_t n = s->len;
  for (; n >= 8; p += 8, n -= 8) {
    uint64_t w;
    memcpy(&w, p, 8);
    h = (h ^ w) * 0xbf58476d1ce4e5b9ull;
    h ^= h >> 31;
  }
  uint64_t w = 0;
  memcpy(&w, p, (size_t)n);
  h = (h ^ w) * 0x94d049bb133111ebull;
  h ^= h >> 29;
  return (int64_t)h;
}

#ifndef STRATA_CORE_RT
// The elements from `from` to `to` (already within 0..len): shares the buffer.
List *strata_list_slice(List *xs, int64_t from, int64_t to) {
  List *l = strata_alloc(sizeof(List));
  strata_dup(xs->buf);
  *l = (List){to - from, xs->buf, xs->off + from};
  return l;
}

List *strata_list_concat(List *a, List *b, int64_t counted) {
  if (b->len == 0) return strata_dup(a), a;
  if (a->len == 0) return strata_dup(b), b;
  Buf *n = buf_new(a->len + b->len);
  memcpy(n->data, a->buf->data + a->off, (size_t)a->len * 8);
  memcpy(n->data + a->len, b->buf->data + b->off, (size_t)b->len * 8);
  dup_slots(n->data, a->len + b->len, counted);
  n->used = a->len + b->len;
  List *l = strata_alloc(sizeof(List));
  *l = (List){a->len + b->len, n, 0};
  return l;
}

// `xs += ys` (core.list's `list_extend`; without core.rt, a new list each
// time).
List *strata_list_extend(List *a, List *b, int64_t counted) { return strata_list_concat(a, b, counted); }

// `s += t` (core.str's `str_append`; without core.rt, a new string each time).
Str *strata_str_append(Str *a, Str *b, _Bool mine) { return strata_concat(a, b); }

// `set_at` on a list something else holds too: a copy of `xs`, its other
// elements held once more, element `i` replaced by `x` (handed over).
List *strata_list_set(List *xs, int64_t i, int64_t x, int64_t counted) {
  Buf *n = buf_new(xs->len);
  memcpy(n->data, xs->buf->data + xs->off, (size_t)xs->len * 8);
  dup_slots(n->data, i, counted);
  dup_slots(n->data + i + 1, xs->len - i - 1, counted);
  n->data[i] = x;
  n->used = xs->len;
  List *l = strata_alloc(sizeof(List));
  *l = (List){xs->len, n, 0};
  return l;
}

List *strata_range(int64_t lo, int64_t hi) {
  int64_t n = hi > lo ? hi - lo : 0;
  List *l = strata_list_new(n);
  for (int64_t i = 0; i < n; i++) l->buf->data[i] = lo + i;
  l->buf->used = n;
  l->len = n;
  return l;
}
#endif

#ifndef STRATA_WASM  // (not in a WebAssembly module: runtime/wasm.h)
// ---- `--copies`: the copies of values a program makes, reported at its end ----
//
// Code compiled with `--copies` (`strata run`, `test` and `build`) calls
// `strata_copied` where a value about to be changed is copied because
// something else still holds it (and `strata_copies_push` /
// `strata_copies_append` before an extension, which copies when its buffer
// can't be extended in place). Each place's copies are added up (how many,
// their bytes, the largest), and listed on standard error when the program
// ends, the most bytes first. Code compiled without it calls none of these.

typedef struct {
  Str *site, *what, *why;
  int64_t kind, times, bytes, most, holders;
} CopySite;

static CopySite *copy_sites;
static int64_t ncopy_sites, capcopy_sites;
static pthread_mutex_t copies_lock = PTHREAD_MUTEX_INITIALIZER;

static _Bool str_same(Str *a, Str *b) { return a == b || (a->len == b->len && !memcmp(a->bytes, b->bytes, (size_t)a->len)); }

// `n` with its thousands separated by commas.
static void copies_count(char *out, size_t size, int64_t n) {
  char d[32];
  int k = snprintf(d, sizeof d, "%lld", (long long)n), j = 0;
  for (int i = 0; i < k && j < (int)size - 2; i++) {
    if (i > 0 && (k - i) % 3 == 0) out[j++] = ',';
    out[j++] = d[i];
  }
  out[j] = 0;
}

static void copies_bytes(char *out, size_t size, int64_t n) {
  char c[40];
  if (n >= 10 * 1000 * 1000) copies_count(c, sizeof c, n / 1000000), snprintf(out, size, "%s MB", c);
  else if (n >= 10 * 1000) copies_count(c, sizeof c, n / 1000), snprintf(out, size, "%s kB", c);
  else copies_count(c, sizeof c, n), snprintf(out, size, "%s bytes", c);
}

static int copies_order(const void *a, const void *b) {
  const CopySite *x = a, *y = b;
  return x->bytes < y->bytes ? 1 : x->bytes > y->bytes ? -1 : 0;
}

static void copies_report(void) {
  fflush(stdout);
  pthread_mutex_lock(&copies_lock);
  if (ncopy_sites == 0) {
    fprintf(stderr, "copies: none\n");
    pthread_mutex_unlock(&copies_lock);
    return;
  }
  qsort(copy_sites, (size_t)ncopy_sites, sizeof(CopySite), copies_order);
  int64_t times = 0, bytes = 0;
  for (int64_t i = 0; i < ncopy_sites; i++) times += copy_sites[i].times, bytes += copy_sites[i].bytes;
  char t[40], b[40], m[40];
  copies_count(t, sizeof t, times);
  copies_bytes(b, sizeof b, bytes);
  fprintf(stderr, "copies: %s cop%s, %s, at %lld place%s (the most bytes first):\n", t, times == 1 ? "y" : "ies", b,
          (long long)ncopy_sites, ncopy_sites == 1 ? "" : "s");
  for (int64_t i = 0; i < ncopy_sites; i++) {
    CopySite *c = &copy_sites[i];
    copies_count(m, sizeof m, c->most);
    copies_count(t, sizeof t, c->times);
    copies_bytes(b, sizeof b, c->bytes);
    const char *unit = c->kind == 3 ? "byte" : c->kind == 4 ? "field" : c->kind == 0 ? "item" : "entr";
    const char *plural = c->most == 1 ? (c->kind == 1 ? "y" : "") : (c->kind == 1 ? "ies" : "s");
    fprintf(stderr, "  copied a %.*s of %s%s %s%s at %.*s: %s time%s, %s (", (int)c->what->len, c->what->bytes,
            c->times > 1 && c->most > 1 ? "up to " : "", m, unit, plural, (int)c->site->len, c->site->bytes, t,
            c->times == 1 ? "" : "s", b);
    if (c->why->len) fprintf(stderr, "%.*s", (int)c->why->len, c->why->bytes);
    else if (c->holders > 1) fprintf(stderr, "shared: held %lld times", (long long)c->holders);
    else fprintf(stderr, "held once, but what holds it is shared");
    fprintf(stderr, ")\n");
  }
  pthread_mutex_unlock(&copies_lock);
}

// How many hold object `p` (its count word's count bits; 0 for a constant).
static int64_t copies_held(void *p) {
  int64_t v = *((int64_t *)p - 1);
  return v > 0 ? v & ((INT64_C(1) << 48) - 1) : 0;
}

static void copies_note(int64_t kind, int64_t items, int64_t bytes, int64_t holders, Str *what, Str *site, Str *why) {
  pthread_mutex_lock(&copies_lock);
  if (capcopy_sites == 0) atexit(copies_report);
  CopySite *c = NULL;
  for (int64_t i = 0; i < ncopy_sites && !c; i++)
    if (copy_sites[i].kind == kind && str_same(copy_sites[i].site, site) && str_same(copy_sites[i].what, what) &&
        str_same(copy_sites[i].why, why))
      c = &copy_sites[i];
  if (!c) {
    if (ncopy_sites == capcopy_sites) {
      capcopy_sites = capcopy_sites ? 2 * capcopy_sites : 16;
      copy_sites = realloc(copy_sites, (size_t)capcopy_sites * sizeof(CopySite));
    }
    c = &copy_sites[ncopy_sites++];
    *c = (CopySite){site, what, why, kind, 0, 0, 0, holders};
  }
  c->times++;
  c->bytes += bytes;
  if (items > c->most) c->most = items;
  if (holders > c->holders) c->holders = holders;
  pthread_mutex_unlock(&copies_lock);
}

static Str *copies_text(Str **cell, const char *c) {
  if (!*cell) *cell = str_c(c);
  return *cell;
}

// A program compiled with `--copies` starts: "copies: none" is reported at
// its end if it copies nothing.
void strata_copies_start(void) {
  pthread_mutex_lock(&copies_lock);
  if (capcopy_sites == 0) {
    atexit(copies_report);
    capcopy_sites = 16;
    copy_sites = malloc((size_t)capcopy_sites * sizeof(CopySite));
  }
  pthread_mutex_unlock(&copies_lock);
}

// A copy of `obj` (`kind`: 0 a list, 1 a dict or set, 3 a string, 4 a record
// or tuple of `n` fields), a `what` (its type), at `site` (a location), `why`
// ("": its count says), unless it is empty or a constant.
void strata_copied(int64_t kind, void *obj, int64_t n, Str *what, Str *site, Str *why) {
  int64_t items, bytes;
  if (kind == 0) {
    items = ((List *)obj)->len;
    bytes = 24 + 8 * items;
  } else if (kind == 1) {
    Tbl *t = obj;
    items = t->es->len;
    bytes = 24 + 24 + 8 * items + (t->idx->len ? 24 + 8 * t->idx->len : 0);
  } else if (kind == 3) {
    items = ((Str *)obj)->len;
    bytes = 8 + items;
  } else {
    items = n;
    bytes = 8 * (n + 1);
  }
  int64_t holders = copies_held(obj);
  // (a constant, `Dict { 1: 2 }`, is made by its first change: not a copy)
  if ((items == 0 && kind != 4) || holders == 0) return;
  static Str *iterated;
  if (kind == 1 && holders == 1 && why->len == 0 && copies_held(((Tbl *)obj)->es) > 1)
    why = copies_text(&iterated, "its entries are held elsewhere too: a `for` over it, or a list taken from it");
  copies_note(kind, items, bytes, holders, what, site, why);
}

// ---- `--memory-sites`: counting operations by site ----

// A program built with `--memory-sites` counts each counting operation at
// its site: codegen's `counted_sites` numbers them and adds to
// `strata_site_counts`, two words a site, with one atomic add each (so the
// counts are exact while tasks run). The first word counts the operation,
// the second, for an allocation, the blocks made in an arena; for a test
// (`unique`, `owned`), the times it found the value held once; for a list
// or string extended (`push`, `append`), the times it was done in place.
int64_t *strata_site_counts;
// The sites' table (codegen's `@strata.sites.text`): a line a site, its
// kind, function, location and code, separated by tabs; its lines, and how
// many.
static const char *site_text;
static const char **site_lines;
static int64_t site_n;

// The first lines of the table are totals by root (codegen's `roots_table`,
// compiler/roots): for each code, the allocations at sites (`root.alloc`),
// the runtime's calls and the objects made during them (`root.rt`), and
// the releases in the program's functions with those that helpers made
// during them (`root.drop`). The code's name is in the function's column.
static int64_t root_n;

// The thread's words for `--memory-sites`' roots: the code of the call
// running, which the program's functions read on entry (a function's
// result goes where its caller's code says), and the releases made inside
// helpers (`drop:`, `unbox:`, …) so far, which a release in the program's
// functions reads before and after. Cost: a call.
int64_t *strata_roots_state(void) {
  static _Thread_local int64_t state[2];
  return state;
}

// Site `i`'s field `k` of its table line (0 kind, 1 function, 2 location,
// 3 code), copied into `out`.
static void site_field(int64_t i, int k, char *out, size_t cap) {
  const char *s = site_lines[i];
  for (int j = 0; j < k && *s && *s != '\n'; s++)
    if (*s == '\t') j++;
  size_t n = 0;
  while (s[n] && s[n] != '\t' && s[n] != '\n') n++;
  if (n >= cap) n = cap - 1;
  memcpy(out, s, n);
  out[n] = 0;
}

static int site_by_count(const void *a, const void *b) {
  int64_t x = strata_site_counts[2 * *(const int64_t *)a], y = strata_site_counts[2 * *(const int64_t *)b];
  if (x != y) return x < y ? 1 : -1;
  return *(const int64_t *)a < *(const int64_t *)b ? -1 : 1;
}

// `unique.p` and `owned.p`: tests the analysis proved hold (compiler/unique),
// still run with `--memory-sites` to compare.
// `runtime`: a call of the runtime's that may allocate (a pointer result),
// with the objects made during it.
static const char *site_kinds[] = {"alloc", "stack", "dup", "release", "unique", "owned", "push", "append", "arena", "unique.p", "owned.p", "runtime"};
#define SITE_KINDS 12
#define SITE_TEST(k) ((k) == 4 || (k) == 5 || (k) == 9 || (k) == 10)

// At the end: the totals by kind and the 20 sites counted most, on stderr;
// with STRATA_MEMORY_SITES=PATH, every site to PATH, most counted first, a
// line each: count, second count, kind, function, location, code (tabs
// between). Allocations made inside the runtime's own functions (a list
// grown, a string joined) have no site: their number is the objects made
// (`strata_memory_allocated`) less the heap blocks the sites made.
// `--memory-sites`' roots, after the sites: for each code that counted
// anything, the allocations at sites (and how many of those an arena made),
// the objects the runtime's functions made, and the releases with those
// they led to inside helpers; then the releases in helpers that no release
// of the program's led to, and the shares that a region would hold (codes
// 1 to 4: statement, loop body, block, function).
static void roots_report(void) {
  int64_t codes = root_n / 3;
  if (codes == 0) return;
  int64_t sum[4] = {0}, scoped[4] = {0}, nested = 0;
  char name[256];
  // (the releases in helpers: sites whose root is `nested`)
  for (int64_t i = root_n; i < site_n; i++) {
    site_field(i, 4, name, sizeof name);
    if (!strcmp(name, "nested")) nested += strata_site_counts[2 * i];
  }
  fprintf(stderr, "memory roots: %-40s %12s %10s %12s %12s %12s\n", "", "allocs", "in arena", "runtime", "releases", "nested");
  for (int64_t c = 0; c < codes; c++) {
    int64_t a = strata_site_counts[2 * c], ar = strata_site_counts[2 * c + 1];
    int64_t r = strata_site_counts[2 * (codes + c) + 1];
    int64_t d = strata_site_counts[2 * (2 * codes + c)], dn = strata_site_counts[2 * (2 * codes + c) + 1];
    int64_t v[4] = {a, r, d, dn};
    for (int k = 0; k < 4; k++) {
      sum[k] += v[k];
      if (c >= 1 && c <= 4) scoped[k] += v[k];
    }
    if (a == 0 && r == 0 && d == 0 && dn == 0) continue;
    site_field(c, 1, name, sizeof name);
    fprintf(stderr, "  %-52s %12lld %10lld %12lld %12lld %12lld\n", name, (long long)a, (long long)ar, (long long)r, (long long)d, (long long)dn);
  }
  fprintf(stderr, "  %-52s %12s %10s %12s %12s %12lld\n", "releases in helpers called outside a release", "", "", "", "",
          (long long)(nested - sum[3]));
  fprintf(stderr, "  %-52s", "scoped (codes 1-4), share of all");
  for (int k = 0; k < 4; k++) {
    if (k == 1) fprintf(stderr, " %10s", "");
    fprintf(stderr, " %11.1f%%", sum[k] ? 100.0 * (double)scoped[k] / (double)sum[k] : 0.0);
  }
  fputc('\n', stderr);
}

// With STRATA_MEMORY_LIVE (core.rt's `strata_live_start`): the tables of
// the heap's live objects by site, and the counts at their peak.
static int64_t *live_tables;
int64_t *strata_live_start(int64_t nsites);

static int64_t *live_peak;
static int live_by_bytes(const void *a, const void *b) {
  int64_t x = live_peak[2 * *(const int64_t *)a + 1], y = live_peak[2 * *(const int64_t *)b + 1];
  if (x != y) return x < y ? 1 : -1;
  return *(const int64_t *)a < *(const int64_t *)b ? -1 : 1;
}

// The heap's live objects at their peak (bytes with count words, a small
// object by its size class), by the site that made them: the 25 holding
// the most, on stderr; with STRATA_MEMORY_LIVE=PATH (not `1`), every site
// to PATH, most bytes first: objects and bytes at the peak, then at the
// end, then the site's table line.
// Objects made inside the runtime's functions are their caller's site's.
// Statement regions and arenas are not counted.
static void live_report(void) {
  if (!live_tables) return;
  int64_t n = live_tables[0];
  live_peak = (int64_t *)live_tables[3];
  int64_t *order = malloc((size_t)(n + 1) * sizeof(int64_t));
  for (int64_t i = 0; i <= n; i++) order[i] = i;
  qsort(order, (size_t)(n + 1), sizeof(int64_t), live_by_bytes);
  fprintf(stderr, "live at the peak: %lld objects, %.1f MB (copied %lld times); now %lld objects, %.1f MB\n",
          (long long)live_tables[11], (double)live_tables[5] / 1048576.0, (long long)live_tables[9],
          (long long)live_tables[10], (double)live_tables[4] / 1048576.0);
  char kind[64], fn[256], code[256];
  for (int64_t j = 0, shown = 0; j <= n && shown < 25; j++) {
    int64_t i = order[j];
    if (live_peak[2 * i + 1] <= 0) break;
    shown++;
    fprintf(stderr, "  %8.1f MB %10lld  ", (double)live_peak[2 * i + 1] / 1048576.0, (long long)live_peak[2 * i]);
    if (i == n) {
      fprintf(stderr, "(no site: made before the first, or by code without sites)\n");
      continue;
    }
    site_field(i, 0, kind, sizeof kind);
    site_field(i, 1, fn, sizeof fn);
    site_field(i, 3, code, sizeof code);
    fprintf(stderr, "%-8s %s  %s\n", kind, fn, code);
  }
  const char *path = getenv("STRATA_MEMORY_LIVE");
  if (path && strcmp(path, "1")) {
    FILE *out = fopen(path, "w");
    if (out) {
      int64_t *end = (int64_t *)live_tables[2];
      fputs("objects\tbytes\tobjects_at_end\tbytes_at_end\tkind\tfunction\tlocation\tcode\troot\n", out);
      for (int64_t j = 0; j <= n; j++) {
        int64_t i = order[j];
        if (live_peak[2 * i] == 0 && live_peak[2 * i + 1] == 0) continue;
        if (i == n) {
          fprintf(out, "%lld\t%lld\t%lld\t%lld\tnone\t\t\t\t\n", (long long)live_peak[2 * i], (long long)live_peak[2 * i + 1],
                  (long long)end[2 * i], (long long)end[2 * i + 1]);
          continue;
        }
        const char *s = site_lines[i];
        size_t m = 0;
        while (s[m] && s[m] != '\n') m++;
        fprintf(out, "%lld\t%lld\t%lld\t%lld\t%.*s\n", (long long)live_peak[2 * i], (long long)live_peak[2 * i + 1],
                (long long)end[2 * i], (long long)end[2 * i + 1], (int)m, s);
      }
      fclose(out);
    } else {
      fprintf(stderr, "memory live: can't write %s\n", path);
    }
  }
  free(order);
}

static void sites_report(void) {
  int64_t total[SITE_KINDS] = {0}, second[SITE_KINDS] = {0}, reached[SITE_KINDS] = {0}, sites[SITE_KINDS] = {0};
  int64_t *order = malloc((size_t)(site_n ? site_n : 1) * sizeof(int64_t));
  int *kind = malloc((size_t)(site_n ? site_n : 1) * sizeof(int));
  char f[256];
  for (int64_t i = 0; i < site_n; i++) {
    order[i] = i;
    if (i < root_n) {
      kind[i] = -1;
      continue;
    }
    site_field(i, 0, f, sizeof f);
    kind[i] = 0;
    for (int k = 0; k < SITE_KINDS; k++)
      if (!strcmp(f, site_kinds[k])) kind[i] = k;
    total[kind[i]] += strata_site_counts[2 * i];
    second[kind[i]] += strata_site_counts[2 * i + 1];
    sites[kind[i]]++;
    if (strata_site_counts[2 * i]) reached[kind[i]]++;
  }
  qsort(order, (size_t)site_n, sizeof(int64_t), site_by_count);
  fprintf(stderr, "memory sites: %lld sites\n", (long long)(site_n - root_n));
  for (int k = 0; k < SITE_KINDS; k++) {
    fprintf(stderr, "  %-8s %12lld at %lld of %lld sites", site_kinds[k], (long long)total[k], (long long)reached[k], (long long)sites[k]);
    if (k == 0) fprintf(stderr, " (heap %lld, arena %lld)", (long long)(total[k] - second[k]), (long long)second[k]);
    if (SITE_TEST(k)) fprintf(stderr, " (held once %lld, shared %lld)", (long long)second[k], (long long)(total[k] - second[k]));
    if (k == 6 || k == 7) fprintf(stderr, " (in place %lld, new buffer %lld)", (long long)second[k], (long long)(total[k] - second[k]));
    if (k == 11) fprintf(stderr, " (objects made %lld)", (long long)second[k]);
    fputc('\n', stderr);
  }
#ifdef STRATA_CORE_RT
  int64_t made = strata_memory_allocated();
#else
  int64_t made = allocated;
#endif
  fprintf(stderr, "  allocations inside the runtime's functions: %lld\n", (long long)(made - (total[0] - second[0])));
  fprintf(stderr, "top sites:\n");
  char fn[256], code[256];
  for (int64_t j = 0, shown = 0; j < site_n && shown < 20; j++) {
    int64_t i = order[j], c = strata_site_counts[2 * i], d = strata_site_counts[2 * i + 1];
    if (c == 0) break;
    if (kind[i] < 0) continue;
    shown++;
    site_field(i, 1, fn, sizeof fn);
    site_field(i, 3, code, sizeof code);
    fprintf(stderr, "  %12lld %-8s", (long long)c, site_kinds[kind[i]]);
    if (kind[i] == 0) fprintf(stderr, " arena %lld", (long long)d);
    if (SITE_TEST(kind[i])) fprintf(stderr, " shared %lld", (long long)(c - d));
    if (kind[i] == 6 || kind[i] == 7) fprintf(stderr, " new buffer %lld", (long long)(c - d));
    if (kind[i] == 11) fprintf(stderr, " made %lld", (long long)d);
    fprintf(stderr, "  %s  %s\n", fn, code);
  }
  const char *path = getenv("STRATA_MEMORY_SITES");
  FILE *out = path && *path ? fopen(path, "w") : NULL;
  if (out) {
    fputs("count\tsecond\tkind\tfunction\tlocation\tcode\troot\n", out);
    for (int64_t j = 0; j < site_n; j++) {
      int64_t i = order[j];
      if (kind[i] < 0) continue;
      const char *s = site_lines[i];
      size_t n = 0;
      while (s[n] && s[n] != '\n') n++;
      fprintf(out, "%lld\t%lld\t%.*s\n", (long long)strata_site_counts[2 * i], (long long)strata_site_counts[2 * i + 1], (int)n, s);
    }
    fclose(out);
  } else if (path && *path) {
    fprintf(stderr, "memory sites: can't write %s\n", path);
  }
  roots_report();
  live_report();
  fflush(stderr);
}

// A program built with `--memory-sites` starts (`main`, after
// `strata_init`): its sites' table `text`, its counters made, all 0, and
// the report registered for the end. Cost: one pass over the table.
void strata_sites_start(const char *text) {
  if (site_text) return;
  site_text = text;
  for (const char *s = text; *s; s++)
    if (*s == '\n') site_n++;
  site_lines = malloc((size_t)(site_n ? site_n : 1) * sizeof(char *));
  int64_t k = 0;
  for (const char *s = text; *s && k < site_n; k++) {
    site_lines[k] = s;
    if (!strncmp(s, "root.", 5)) root_n = k + 1;
    while (*s && *s != '\n') s++;
    if (*s) s++;
  }
  strata_site_counts = calloc((size_t)(2 * site_n + 2), sizeof(int64_t));
#ifdef STRATA_CORE_RT
  if (getenv("STRATA_MEMORY_LIVE") && !checking) live_tables = strata_live_start(site_n);
#endif
  atexit(sites_report);
}

// Before `push` (`n` 1) or `xs += ys` (`n` the length of `ys`): a copy when
// a slot of `xs`'s buffer it needs is taken already (another list made from
// the same one grew past it, or `xs` is a slice); running out of room only
// grows the buffer (doubling, not counted).
void strata_copies_push(List *xs, int64_t n, Str *what, Str *site) {
  static Str *why;
  if (xs->len == 0 || n == 0 || xs->off + xs->len == xs->buf->used) return;
  copies_note(0, xs->len, 24 + 8 * xs->len, copies_held(xs->buf), what, site,
              copies_text(&why, "its buffer is used past its end: another list made from it grew, or it is a slice"));
}

// Before `s += t` (`mine`: nothing but the variable holds what holds `s`):
// a copy when `s` can't be extended where it is because something else
// holds it.
void strata_copies_append(Str *s, _Bool mine, Str *site) {
  static Str *what, *none, *outer;
  if (s->len == 0 || (mine && copies_held(s) == 1)) return;
  copies_note(3, s->len, 8 + s->len, copies_held(s), copies_text(&what, "String"), site,
              mine ? copies_text(&none, "") : copies_text(&outer, "held once, but what holds it is shared"));
}

// Whether to color what goes to stream `fd`: a terminal, unless `NO_COLOR`
// is set or `TERM` is `dumb`; `FORCE_COLOR` forces it (as std.term decides).
_Bool strata_host_terminal(int64_t fd);
static _Bool colors(int fd) {
  const char *f = getenv("FORCE_COLOR");
  if (f && *f) return 1;
  const char *n = getenv("NO_COLOR");
  if (n && *n) return 0;
  const char *t = getenv("TERM");
  if (t && !strcmp(t, "dumb")) return 0;
  return strata_host_terminal(fd);
}

// `main` returned `Err(e)` (`error:` in red on a terminal).
void strata_main_error(Str *shown) {
  fflush(stdout);
  if (colors(2)) fprintf(stderr, "\x1b[1;31merror:\x1b[0m %.*s\n", (int)shown->len, shown->bytes);
  else fprintf(stderr, "error: %.*s\n", (int)shown->len, shown->bytes);
}

#endif  // STRATA_WASM
// ---- output ----

void strata_print(Str *s) {
#ifdef STRATA_WASM
  // (to the host: no tests run in a module)
  write(1, s->bytes, (size_t)s->len);
  write(1, "\n", 1);
#else
  if (RS->capturing) {
    keep_printed(s->bytes, (size_t)s->len);
    keep_printed("\n", 1);
    return;
  }
  flockfile(stdout);
  fwrite(s->bytes, 1, (size_t)s->len, stdout);
  fputc('\n', stdout);
  funlockfile(stdout);
#endif
}

#ifndef STRATA_WASM  // (not in a WebAssembly module: runtime/wasm.h)
// ---- the system (the `host_*` operations of std) ----
//
// A failure is a kind and a message, an OS error written as "No such file
// or directory (os error 2)". The generated code wraps results in `Option`
// and `Result`, whose tags only it knows.

static int prog_argc;
// The program's name, as `--help` shows it: its file's, without the folder.
static char *prog_name = "main";
static char **prog_argv;

// Running out of stack (deep recursion) is a fault: a guard page hit near
// the end of the thread's stack, caught on a stack of
// its own, is `strata_fault` (so a test's trap catches it too). Any other
// bad access is reported as a crash.

void strata_init(int32_t argc, char **argv);
static void on_segv(int sig, siginfo_t *info, void *ctx) {
  char *at = info->si_addr;
  if (stack_hi && at < stack_hi && at >= stack_lo - 65536) strata_fault(6, str_c("stack overflow (recursion too deep)"));
  // a crash in a fuzz case (`verify` running a function in the compiler's
  // own process): the case ends, not the compiler, which reads "crash" as
  // a case it could not run
  if (RS->trap && RS->counting) {
    RS->counting = 0;
    strata_fault(4, str_c(sig == SIGBUS ? "crash (signal SIGBUS)" : "crash (signal SIGSEGV)"));
  }
  // a crash: what was running, then the signal as it would have been
  fflush(stdout);
  fprintf(stderr, "crash (signal %d) in:\n", sig);
  if (getenv("STRATA_CRASH_PC")) {
    ucontext_t *uc = ctx;
#ifdef __APPLE__
    fprintf(stderr, "  at %p, pc %p lr %p sp %p (strata_init at %p)\n", info->si_addr, (void *)uc->uc_mcontext->__ss.__pc, (void *)uc->uc_mcontext->__ss.__lr, (void *)uc->uc_mcontext->__ss.__sp, (void *)strata_init);
#else
    (void)uc;
    fprintf(stderr, "  at %p (strata_init at %p)\n", info->si_addr, (void *)strata_init);
#endif
  }
  print_stack();
  signal(sig, SIG_DFL);
  raise(sig);
}

// Once per thread: the thread's stack (the JIT runs on strata's own, larger
// than the process's limit) and a stack for the handler.
static _Thread_local char *alt;

static void catch_overflow(void) {
  if (stack_hi) return;
  if (!alt) alt = malloc(65536);
  stack_t ss = {.ss_sp = alt, .ss_size = 65536, .ss_flags = 0};
  sigaltstack(&ss, NULL);
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_sigaction = on_segv;
  sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
  sigaction(SIGSEGV, &sa, NULL);
  sigaction(SIGBUS, &sa, NULL);
#ifdef __APPLE__
  stack_hi = pthread_get_stackaddr_np(pthread_self());
  stack_lo = stack_hi - pthread_get_stacksize_np(pthread_self());
#else
  pthread_attr_t a;
  void *addr;
  size_t size;
  if (pthread_getattr_np(pthread_self(), &a) == 0) {
    pthread_attr_getstack(&a, &addr, &size);
    pthread_attr_destroy(&a);
    stack_lo = addr;
    stack_hi = (char *)addr + size;
  }
#endif
}

// Sets the generators' state to `seed`; returns the state it replaces.
int64_t strata_swap_seed(int64_t seed) {
  int64_t old = (int64_t)RS->rng;
  RS->rng = (uint64_t)seed;
  return old;
}

// The program's arguments, without its name; a closed pipe ends it quietly.
void strata_init(int32_t argc, char **argv) {
  CALLS.runs = 0;
  RS->rng = 7;
  catch_overflow();
  prog_argc = argc > 0 ? argc - 1 : 0;
  prog_argv = argv + 1;
  if (argc > 0 && argv[0]) prog_name = argv[0];
  signal(SIGPIPE, SIG_IGN);
  // (what compile-time code made before, in this process, isn't the program's)
  static _Bool registered;
  const char *m = getenv("STRATA_MEMORY");
  checking = m && !strcmp(m, "check");
#ifdef STRATA_CORE_RT
  strata_memory_start(checking);
#else
  allocated = freed = 0;
  nmade = 0;
#endif
  set_threaded(THREADED);
  if (m && !registered) registered = 1, atexit(memory_stats);
}

// A library's start (`strata build --lib`), when it is loaded, before the
// host calls what it exports: the runtime set up as for a program, but the
// host keeps its signals, and there are no arguments.
void strata_lib_init(void) {
  CALLS.runs = 0;
  RS->rng = 7;
  const char *m = getenv("STRATA_MEMORY");
  checking = m && !strcmp(m, "check");
#ifdef STRATA_CORE_RT
  strata_memory_start(checking);
#else
  allocated = freed = 0;
  nmade = 0;
#endif
  set_threaded(THREADED);
}

// A string a library's export returned (`derive C`, `derive Python`), freed:
// for a host that doesn't call C's `free` itself (Python's ctypes). A
// library exports it beside its derives' symbols.
void strata_string_free(char *p) { free(p); }

Str *strata_prog_name(void) {
  const char *slash = strrchr(prog_name, '/');
  return str_c(slash ? slash + 1 : prog_name);
}

// The options could not be read. Prints the help asked for on standard
// output, its headings (`Usage:`, `Options:`…) in bold on a terminal, or
// what is wrong with the arguments on standard error, `error:` in red.
void strata_options_error(_Bool help, Str *text) {
  if (help) {
    _Bool on = colors(1);
    const char *s = text->bytes, *end = s + text->len;
    while (s < end) {
      const char *nl = memchr(s, '\n', (size_t)(end - s));
      const char *e = nl ? nl : end;
      // a heading: a capitalized word or two at the start, then `:`
      const char *c = memchr(s, ':', (size_t)(e - s));
      _Bool heading = on && c && s[0] >= 'A' && s[0] <= 'Z' && (c + 1 == e || c[1] == ' ') && c - s < 20 && !memchr(s, '`', (size_t)(c - s));
      if (heading) {
        fputs("\x1b[1m", stdout);
        fwrite(s, 1, (size_t)(c + 1 - s), stdout);
        fputs("\x1b[0m", stdout);
        fwrite(c + 1, 1, (size_t)(e - c - 1), stdout);
      } else {
        fwrite(s, 1, (size_t)(e - s), stdout);
      }
      if (nl) fputc('\n', stdout);
      s = nl ? nl + 1 : end;
    }
    fflush(stdout);
  } else {
    fflush(stdout);
    if (colors(2)) fprintf(stderr, "\x1b[1;31merror:\x1b[0m %.*s\n", (int)text->len, text->bytes);
    else fprintf(stderr, "error: %.*s\n", (int)text->len, text->bytes);
  }
}

// A C copy of `s`, for the OS: valid until this thread's next call (one
// buffer per thread, reused: tasks run on threads of their own, and a buffer
// shared by them let one task's path replace another's between `cstr` and the
// call, so that a `remove` removed another task's file).
static char *cstr(Str *s) {
  static _Thread_local char *c;
  static _Thread_local size_t cap;
  if ((size_t)s->len + 1 > cap) c = realloc(c, cap = (size_t)s->len + 1);
  memcpy(c, s->bytes, (size_t)s->len);
  c[s->len] = 0;
  return c;
}

// The failure in `errno`, as (kind, message).
static void os_error(Str **kind, Str **msg) {
  int e = errno;
  const char *k = "other";
  if (e == ENOENT) k = "not_found";
  else if (e == EACCES || e == EPERM) k = "permission_denied";
  else if (e == EEXIST) k = "already_exists";
  else if (e == ENOTDIR) k = "not_a_directory";
  else if (e == EISDIR) k = "is_a_directory";
  char buf[300], text[200];
  if (strerror_r(e, text, sizeof text) != 0) snprintf(text, sizeof text, "error %d", e);
  snprintf(buf, sizeof buf, "%s (os error %d)", text, e);
  *kind = str_c(k);
  *msg = str_c(buf);
}

// Whether `s` holds a NUL byte. C would read a name as ending there, so no
// path, argument or variable name may hold one.
static _Bool has_nul(Str *s) { return memchr(s->bytes, 0, (size_t)s->len) != NULL; }

static void nul_error(Str **kind, Str **msg) {
  *kind = str_c("other");
  *msg = str_c("a path can't hold a NUL byte");
}

// The host's text `b` (`n` bytes) as a string, each byte that isn't part of
// valid UTF-8 replaced by U+FFFD: for what can't report an error (a line of
// input, a variable, an argument, the current folder).
static Str *str_lossy(const char *b, size_t n) {
  size_t ok = utf8_valid(b, n);
  if (ok == n) return str_from(b, (int64_t)n);
  char *o = malloc(n * 3 + 1);
  if (!o) strata_fault(6, str_c("out of memory"));
  size_t len = 0, i = 0;
  while (i < n) {
    size_t v = utf8_valid(b + i, n - i);
    memcpy(o + len, b + i, v);
    len += v;
    i += v;
    if (i < n) {
      memcpy(o + len, "\xEF\xBF\xBD", 3);
      len += 3;
      i++;
    }
  }
  Str *s = str_from(o, (int64_t)len);
  free(o);
  return s;
}

// Bytes `b` (`n` of them) as a string of as many code points, each byte's
// value (U+0000 to U+00FF): bytes carried through text.
static Str *str_of_bytes(const char *b, size_t n) {
  char *o = malloc(n * 2 + 1);
  if (!o) strata_fault(6, str_c("out of memory"));
  size_t len = 0;
  for (size_t i = 0; i < n; i++) {
    unsigned char c = (unsigned char)b[i];
    if (c < 0x80) o[len++] = (char)c;
    else {
      o[len++] = (char)(0xC0 | (c >> 6));
      o[len++] = (char)(0x80 | (c & 0x3F));
    }
  }
  Str *s = str_from(o, (int64_t)len);
  free(o);
  return s;
}

// The host's text `b` (`n` bytes) as a string, or NULL with the failure
// (`what` isn't UTF-8 text) when it isn't valid UTF-8.
static Str *str_text(const char *b, size_t n, const char *what, Str **kind, Str **msg) {
  if (utf8_valid(b, n) == n) return str_from(b, (int64_t)n);
  *kind = str_c("other");
  char buf[300];
  snprintf(buf, sizeof buf, "%s isn't UTF-8 text", what);
  *msg = str_c(buf);
  return NULL;
}

void strata_host_write(int64_t fd, Str *text) {
  // in a test, the terminal's output is the test's own, as `print`'s is
  if (RS->capturing) {
    keep_printed(text->bytes, (size_t)text->len);
    return;
  }
  FILE *f = fd == 2 ? stderr : stdout;
  if (fd == 2) fflush(stdout);
  if (fwrite(text->bytes, 1, (size_t)text->len, f) < (size_t)text->len || fflush(f) != 0) {
    if (errno == EPIPE) exit(0);
  }
}

// Whether `f` has input read from its descriptor and not taken yet (then a
// `getc` doesn't wait). Platforms whose `FILE` we can't look into say no:
// a line already buffered there waits for more input (or the end) first.
static _Bool input_buffered(FILE *f) {
#if defined(__APPLE__) || defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
  return f->_r > 0;
#elif defined(__GLIBC__)
  return f->_IO_read_ptr < f->_IO_read_end;
#else
  (void)f;
  return 0;
#endif
}

// A line without its end, or NULL at the end of the input. In a task (or a
// test) it can be cancelled while it waits: NULL then too, and the compiled
// code leaves (`cancel_point`); what it had read of the line is dropped.
Str *strata_host_read_line(void) {
  if (!self_task && !contained) {
    size_t cap = 0;
    char *line = NULL;
    ssize_t n = getline(&line, &cap, stdin);
    if (n <= 0) {
      free(line);
      return NULL;
    }
    if (n > 0 && line[n - 1] == '\n') n--;
    if (n > 0 && line[n - 1] == '\r') n--;
    Str *s = str_lossy(line, (size_t)n);
    free(line);
    return s;
  }
  // a character at a time from stdin's buffer; before each refill, a
  // cancellable wait for the descriptor (the refill then takes what is there)
  size_t cap = 128, n = 0;
  char *line = malloc(cap);
  int c = EOF;
  // (stdin isn't locked across the wait: another task reading it would be
  // stuck on the lock, where it can't be cancelled)
  for (;;) {
    if (!input_buffered(stdin) && !wait_readable(fileno(stdin))) {
      free(line);
      return NULL;
    }
    c = getc(stdin);
    if (c == EOF) break;
    if (n + 1 >= cap) line = realloc(line, cap *= 2);
    line[n++] = (char)c;
    if (c == '\n') break;
  }
  if (n == 0 && c == EOF) {
    free(line);
    return NULL;
  }
  if (n > 0 && line[n - 1] == '\n') n--;
  if (n > 0 && line[n - 1] == '\r') n--;
  Str *s = str_lossy(line, n);
  free(line);
  return s;
}

static Str *read_stdin(Str **kind, Str **msg);

// A file read or written on a helper thread (`strata_blocking`): the task
// waits, its carrier runs the others. Only the system calls run there; the
// strings are made back on the task's thread.
typedef struct {
  char *path;
  const char *mode;
  const uint8_t *in;
  size_t in_len;
  char *buf;
  size_t len;
  int err;
} FileJob;

static void read_job(void *arg) {
  FileJob *j = arg;
  FILE *f = fopen(j->path, "rb");
  struct stat st;
  if (!f) {
    j->err = errno;
    return;
  }
  if (fstat(fileno(f), &st) == 0 && S_ISDIR(st.st_mode)) {
    j->err = EISDIR;
    fclose(f);
    return;
  }
  size_t cap = 4096, len = 0;
  char *buf = malloc(cap);
  ssize_t got = 0;
  while (buf && ((got = read(fileno(f), buf + len, cap - len)) > 0 || (got < 0 && errno == EINTR))) {
    if (got < 0) continue;
    len += (size_t)got;
    if (len == cap) {
      char *more = realloc(buf, cap *= 2);
      if (!more) free(buf);
      buf = more;
    }
  }
  if (!buf || got < 0) {
    j->err = buf ? errno : ENOMEM;
    free(buf);
    fclose(f);
    return;
  }
  fclose(f);
  j->buf = buf;
  j->len = len;
}

static void write_job(void *arg) {
  FileJob *j = arg;
  FILE *f = fopen(j->path, j->mode);
  if (!f) {
    j->err = errno;
    return;
  }
  if (fwrite(j->in, 1, j->in_len, f) < j->in_len) j->err = errno ? errno : EIO;
  fclose(f);
}

// The file's bytes, as a string not checked to be UTF-8 (NULL with the
// failure). "/dev/stdin" is what is left of standard input, after the lines
// `read_line` took from its buffer.
static Str *read_file_bytes(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return NULL;
  }
  if (path->len == 10 && !memcmp(path->bytes, "/dev/stdin", 10)) return read_stdin(kind, msg);
  FileJob j = {strdup(cstr(path)), "rb", NULL, 0, NULL, 0, 0};
  strata_blocking(read_job, &j);
  free(j.path);
  if (j.err) {
    errno = j.err;
    os_error(kind, msg);
    return NULL;
  }
  Str *s = str_from(j.buf, (int64_t)j.len);
  free(j.buf);
  return s;
}

// The file as text: an error when it isn't UTF-8.
Str *strata_host_read_file(Str *path, Str **kind, Str **msg) {
  Str *s = read_file_bytes(path, kind, msg);
  if (!s || utf8_valid(s->bytes, (size_t)s->len) == (size_t)s->len) return s;
  if (strata_release(s)) strata_free(s);
  *kind = str_c("other");
  *msg = str_c(path->len == 10 && !memcmp(path->bytes, "/dev/stdin", 10) ? "standard input isn't UTF-8 text" : "the file isn't UTF-8 text");
  return NULL;
}

// The file's bytes, each a small `Int`.
List *strata_host_read_bytes(Str *path, Str **kind, Str **msg) {
  Str *s = read_file_bytes(path, kind, msg);
  if (!s) return NULL;
  List *l = strata_list_new(s->len);
  for (int64_t i = 0; i < s->len; i++) l = append(l, (int64_t)(unsigned char)s->bytes[i]);
  if (strata_release(s)) strata_free(s);
  return l;
}

_Bool strata_host_write_file(Str *path, Str *text, _Bool append, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return 0;
  }
  FileJob j = {strdup(cstr(path)), append ? "ab" : "wb", (const uint8_t *)text->bytes, (size_t)text->len, NULL, 0, 0};
  strata_blocking(write_job, &j);
  free(j.path);
  if (j.err) {
    errno = j.err;
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

_Bool strata_host_exists(Str *path) {
  struct stat st;
  return !has_nul(path) && stat(cstr(path), &st) == 0;
}

static int by_name(const void *a, const void *b) {
  Str *x = *(Str *const *)a, *y = *(Str *const *)b;
  return (int)strata_str_cmp(x, y);
}

// The names in a directory, sorted.
List *strata_host_list_dir(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return NULL;
  }
  DIR *d = opendir(cstr(path));
  if (!d) {
    os_error(kind, msg);
    return NULL;
  }
  Str **names = NULL;
  size_t n = 0, cap = 0;
  struct dirent *e;
  while ((e = readdir(d))) {
    if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
    Str *name = str_text(e->d_name, strlen(e->d_name), "a name in the folder", kind, msg);
    if (!name) {
      closedir(d);
      for (size_t i = 0; i < n; i++) str_drop(names[i]);
      free(names);
      return NULL;
    }
    if (n == cap) names = realloc(names, (cap = cap ? cap * 2 : 16) * sizeof *names);
    names[n++] = name;
  }
  closedir(d);
  List *l = strata_list_new((int64_t)n);
  for (size_t i = 0; i < n; i++) l = append(l, (int64_t)(intptr_t)names[i]);
  free(names);
  qsort(l->buf->data + l->off, (size_t)l->len, 8, by_name);
  return l;
}

// `mkdir -p`.
_Bool strata_host_make_dir(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return 0;
  }
  char *p = cstr(path);
  for (char *c = p + 1; *c; c++) {
    if (*c != '/') continue;
    *c = 0;
    if (mkdir(p, 0777) != 0 && errno != EEXIST) {
      os_error(kind, msg);
      return 0;
    }
    *c = '/';
  }
  struct stat st;
  if (mkdir(p, 0777) != 0 && !(errno == EEXIST && stat(p, &st) == 0 && S_ISDIR(st.st_mode))) {
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

_Bool strata_host_remove(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return 0;
  }
  char *p = cstr(path);
  struct stat st;
  int r = stat(p, &st) == 0 && S_ISDIR(st.st_mode) ? rmdir(p) : unlink(p);
  if (r != 0) {
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

// Whether `path` is a folder (following links).
_Bool strata_host_is_dir(Str *path) {
  struct stat st;
  return !has_nul(path) && stat(cstr(path), &st) == 0 && S_ISDIR(st.st_mode);
}

// Replace the file's contents with `bytes` (each an `Int` from 0 to 255).
_Bool strata_host_write_bytes(Str *path, List *bytes, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return 0;
  }
  FILE *f = fopen(cstr(path), "wb");
  if (!f) {
    os_error(kind, msg);
    return 0;
  }
  size_t n = (size_t)bytes->len;
  unsigned char *buf = malloc(n ? n : 1);
  for (size_t i = 0; i < n; i++) buf[i] = (unsigned char)bytes->buf->data[bytes->off + (int64_t)i];
  size_t put = fwrite(buf, 1, n, f);
  free(buf);
  if (put < n) {
    os_error(kind, msg);
    fclose(f);
    return 0;
  }
  if (fclose(f) != 0) {
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

// Move a file or folder (replacing a file at `to`).
_Bool strata_host_rename(Str *from, Str *to, Str **kind, Str **msg) {
  if (has_nul(from) || has_nul(to)) {
    nul_error(kind, msg);
    return 0;
  }
  char *a = strndup(from->bytes, (size_t)from->len);
  int r = rename(a, cstr(to));
  free(a);
  if (r != 0) {
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

static int remove_tree(const char *p) {
  struct stat st;
  if (lstat(p, &st) != 0) return -1;
  if (!S_ISDIR(st.st_mode)) return unlink(p);
  DIR *d = opendir(p);
  if (!d) return -1;
  struct dirent *e;
  int r = 0;
  while (r == 0 && (e = readdir(d))) {
    if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
    size_t n = strlen(p) + strlen(e->d_name) + 2;
    char *c = malloc(n);
    snprintf(c, n, "%s/%s", p, e->d_name);
    r = remove_tree(c);
    free(c);
  }
  closedir(d);
  return r == 0 ? rmdir(p) : r;
}

// Remove a file, or a folder and all it holds (`rm -r`; links are removed,
// not followed).
_Bool strata_host_remove_all(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return 0;
  }
  char *p = strndup(path->bytes, (size_t)path->len);
  int r = remove_tree(p);
  free(p);
  if (r != 0) {
    os_error(kind, msg);
    return 0;
  }
  return 1;
}

// The absolute path, links and `..` resolved; the file must exist.
Str *strata_host_absolute(Str *path, Str **kind, Str **msg) {
  if (has_nul(path)) {
    nul_error(kind, msg);
    return NULL;
  }
  char *r = realpath(cstr(path), NULL);
  if (!r) {
    os_error(kind, msg);
    return NULL;
  }
  Str *s = str_text(r, strlen(r), "the path", kind, msg);
  free(r);
  return s;
}

// The current folder, absolute (`""` if it was removed).
Str *strata_host_current_dir(void) {
  char *r = getcwd(NULL, 0);
  Str *s = str_lossy(r ? r : "", r ? strlen(r) : 0);
  free(r);
  return s;
}

// What is left of standard input, whole: what `read_line` left in its
// buffer, then the rest read from the descriptor. NULL with the failure when
// a read fails.
static _Bool input_buffered(FILE *f);
static Str *read_stdin(Str **kind, Str **msg) {
  size_t cap = 4096, len = 0;
  char *buf = malloc(cap);
  if (!buf) strata_fault(6, str_c("out of memory"));
  for (;;) {
    if (len == cap) {
      buf = realloc(buf, cap *= 2);
      if (!buf) strata_fault(6, str_c("out of memory"));
    }
    ssize_t got;
    if (input_buffered(stdin)) {
      buf[len] = (char)getc(stdin);
      got = 1;
    } else {
      got = read(fileno(stdin), buf + len, cap - len);
    }
    if (got == 0) break;
    if (got < 0 && errno == EINTR) continue;
    if (got < 0) {
      free(buf);
      os_error(kind, msg);
      return NULL;
    }
    len += (size_t)got;
  }
  Str *s = str_from(buf, (int64_t)len);
  free(buf);
  return s;
}

// Whether standard output goes to a pager that shows it on a terminal
// (`strata`'s, compiler/c/driver.c): it counts as one.
static _Bool stdout_paged = 0;
void strata_host_paged(void) { stdout_paged = 1; }

// Whether a stream (0: standard input, 1: output, 2: error) is a terminal
// (not a pipe or a file), or a pager on one.
_Bool strata_host_terminal(int64_t fd) { return (fd == 1 && stdout_paged) || (fd >= 0 && fd <= 2 && isatty((int)fd)); }

List *strata_host_args(void) {
  List *l = strata_list_new(prog_argc);
  for (int i = 0; i < prog_argc; i++) l = append(l, (int64_t)(intptr_t)str_lossy(prog_argv[i], strlen(prog_argv[i])));
  return l;
}

Str *strata_host_env_var(Str *name) {
  const char *v = has_nul(name) ? NULL : getenv(cstr(name));
  return v ? str_lossy(v, strlen(v)) : NULL;
}

int64_t strata_pid(void) { return (int64_t)getpid(); }

// Appends what one `read` of `fd` gives to `*b`; NULL at the end or on an
// error.
static Str *read_all_into(char **b, size_t *n, size_t *cap, int fd) {
  char tmp[65536];
  ssize_t r = read(fd, tmp, sizeof tmp);
  if (r <= 0) return NULL;
  if (*n + (size_t)r > *cap) *b = realloc(*b, *cap = (*n + (size_t)r) * 2);
  memcpy(*b + *n, tmp, (size_t)r);
  *n += (size_t)r;
  return (Str *)1;
}

// The environment for a child: this process's, with each `NAME=VALUE` of
// `env` set (replacing the variable of that name).
static char **child_environ(List *env) {
  extern char **environ;
  size_t n = 0;
  while (environ[n]) n++;
  char **out = calloc(n + (size_t)env->len + 1, sizeof(char *));
  size_t k = 0;
  for (size_t i = 0; i < n; i++) {
    const char *eq = strchr(environ[i], '=');
    size_t name = eq ? (size_t)(eq - environ[i]) : strlen(environ[i]);
    _Bool replaced = 0;
    for (int64_t j = 0; j < env->len && !replaced; j++) {
      Str *v = (Str *)(intptr_t)env->buf->data[env->off + j];
      replaced = (size_t)v->len > name && v->bytes[name] == '=' && !memcmp(v->bytes, environ[i], name);
    }
    if (!replaced) out[k++] = strdup(environ[i]);
  }
  for (int64_t j = 0; j < env->len; j++) {
    Str *v = (Str *)(intptr_t)env->buf->data[env->off + j];
    out[k++] = strndup(v->bytes, (size_t)v->len);
  }
  out[k] = NULL;
  return out;
}

// A pipe whose ends are closed in programs this process starts (FD_CLOEXEC);
// the runs below also start them with POSIX_SPAWN_CLOEXEC_DEFAULT, which
// covers the moment between `pipe` and `fcntl`.
static int cloexec_pipe(int p[2]) {
  if (pipe(p) != 0) return -1;
  fcntl(p[0], F_SETFD, FD_CLOEXEC);
  fcntl(p[1], F_SETFD, FD_CLOEXEC);
  return 0;
}

// Runs a program, looked up in PATH and never through a shell, with its
// arguments in a working directory (`""`: this process's), and waits. Gives
// `[exit code, stdout, stderr]`, the code as decimal text (128 + the signal
// for a program killed by one, as shells do), or NULL and the failure when
// it can't be started.
// - `input` is written to its standard input, which is then closed.
// - `env` holds `NAME=VALUE`s set for it.
// - `inherit`: it uses this process's standard input, output and error (a
//   terminal, for an editor), and `[code, "", ""]` comes back.
List *strata_host_run(Str *program, List *args, Str *dir, Str *input, List *env, _Bool inherit, Str **kind, Str **msg) {
  _Bool nul = has_nul(program) || has_nul(dir);
  for (int64_t i = 0; i < args->len && !nul; i++) nul = has_nul((Str *)(intptr_t)args->buf->data[args->off + i]);
  for (int64_t i = 0; i < env->len && !nul; i++) nul = has_nul((Str *)(intptr_t)env->buf->data[env->off + i]);
  if (nul) {
    *kind = str_c("other");
    *msg = str_c("a program, argument, folder or variable can't hold a NUL byte");
    return NULL;
  }
  int64_t argc = args->len;
  char **argv = calloc((size_t)argc + 2, sizeof(char *));
  argv[0] = strndup(program->bytes, (size_t)program->len);
  for (int64_t i = 0; i < argc; i++) {
    Str *a = (Str *)(intptr_t)args->buf->data[args->off + i];
    argv[i + 1] = strndup(a->bytes, (size_t)a->len);
  }
  int out[2] = {-1, -1}, err[2] = {-1, -1}, in[2] = {-1, -1};
  _Bool feed = !inherit && input->len > 0;
  if (!inherit) {
    if (cloexec_pipe(out) != 0) { os_error(kind, msg); return NULL; }
    if (cloexec_pipe(err) != 0) { os_error(kind, msg); close(out[0]); close(out[1]); return NULL; }
    if (feed && cloexec_pipe(in) != 0) { os_error(kind, msg); close(out[0]); close(out[1]); close(err[0]); close(err[1]); return NULL; }
  }
  // The child gets only the descriptors set up here (0, 1 and 2). Tasks run
  // programs at the same time, and a pipe of one task's run left open in
  // another's child would keep its program's standard input and output from
  // ending.
  posix_spawnattr_t at;
  posix_spawnattr_init(&at);
#ifdef POSIX_SPAWN_CLOEXEC_DEFAULT
  posix_spawnattr_setflags(&at, POSIX_SPAWN_CLOEXEC_DEFAULT);
#endif
  posix_spawn_file_actions_t fa;
  posix_spawn_file_actions_init(&fa);
  if (inherit) {
#ifdef __APPLE__
    for (int k = 0; k <= 2; k++) posix_spawn_file_actions_addinherit_np(&fa, k);
#endif
  } else {
    if (feed) {
      posix_spawn_file_actions_adddup2(&fa, in[0], 0);
      posix_spawn_file_actions_addclose(&fa, in[0]);
      posix_spawn_file_actions_addclose(&fa, in[1]);
    } else {
      posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0);
    }
    posix_spawn_file_actions_adddup2(&fa, out[1], 1);
    posix_spawn_file_actions_adddup2(&fa, err[1], 2);
    posix_spawn_file_actions_addclose(&fa, out[0]);
    posix_spawn_file_actions_addclose(&fa, err[0]);
    posix_spawn_file_actions_addclose(&fa, out[1]);
    posix_spawn_file_actions_addclose(&fa, err[1]);
  }
  if (inherit) {
    fflush(stdout);
    fflush(stderr);
  }
  char *d = dir->len ? strndup(dir->bytes, (size_t)dir->len) : NULL;
  if (d) posix_spawn_file_actions_addchdir_np(&fa, d);
  char **envp = child_environ(env);
  pid_t pid;
  int e = posix_spawnp(&pid, argv[0], &fa, &at, argv, envp);
  posix_spawn_file_actions_destroy(&fa);
  posix_spawnattr_destroy(&at);
  for (char **v = envp; *v; v++) free(*v);
  free(envp);
  if (!inherit) {
    close(out[1]);
    close(err[1]);
  }
  if (feed) close(in[0]);
  for (int64_t i = 0; i <= argc; i++) free(argv[i]);
  free(argv);
  if (e != 0) {
    if (!inherit) {
      close(out[0]);
      close(err[0]);
    }
    if (feed) close(in[1]);
    errno = e;
    os_error(kind, msg);
    char buf[600];
    snprintf(buf, sizeof buf, "can't run `%.*s`%s%s: %.*s", (int)program->len, program->bytes,
             d ? " in " : "", d ? d : "", (int)(*msg)->len, (*msg)->bytes);
    free(d);
    // the OS's message is inside the fuller one
    str_drop(*msg);
    *msg = str_c(buf);
    return NULL;
  }
  free(d);
  char *ob = NULL, *eb = NULL;
  size_t on = 0, oc = 0, en = 0, ec = 0;
  if (!inherit) {
    // the input is written as the child reads it, while its output is taken
    // (a child that writes before it reads all its input must not block us)
    size_t sent = 0;
    // (a child that exits without reading breaks its pipe: the write fails
    // with EPIPE, no SIGPIPE; set on the pipe, not by `signal`, which is the
    // whole process's and raced between tasks)
    if (feed) {
      fcntl(in[1], F_SETFL, fcntl(in[1], F_GETFL) | O_NONBLOCK);
#ifdef F_SETNOSIGPIPE
      fcntl(in[1], F_SETNOSIGPIPE, 1);
#endif
    }
    struct pollfd fds[3] = {{out[0], POLLIN, 0}, {err[0], POLLIN, 0}, {feed ? in[1] : -1, POLLOUT, 0}};
    int open_fds = 2;
    while (open_fds > 0 || fds[2].fd >= 0) {
      if (poll(fds, 3, -1) < 0) {
        if (errno == EINTR) continue;
        break;
      }
      for (int k = 0; k < 2; k++) {
        if (fds[k].fd < 0 || !(fds[k].revents & (POLLIN | POLLHUP | POLLERR))) continue;
        if (!(k == 0 ? read_all_into(&ob, &on, &oc, fds[k].fd) : read_all_into(&eb, &en, &ec, fds[k].fd))) {
          close(fds[k].fd);
          fds[k].fd = -1;
          open_fds--;
        }
      }
      if (fds[2].fd >= 0 && fds[2].revents) {
        ssize_t w = (fds[2].revents & POLLOUT) ? write(fds[2].fd, input->bytes + sent, (size_t)input->len - sent) : -1;
        if (w > 0) sent += (size_t)w;
        if (w < 0 && errno == EAGAIN) continue;
        if (w < 0 || sent == (size_t)input->len) {
          close(fds[2].fd);
          fds[2].fd = -1;
        }
      }
    }
  }
  int status = 0;
  while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
  int code = WIFEXITED(status) ? WEXITSTATUS(status) : WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -1;
  char cbuf[24];
  snprintf(cbuf, sizeof cbuf, "%d", code);
  // [code, out, err]; when either isn't UTF-8, [code, out, err, "bytes"]
  // with each byte of both one code point (U+0000 to U+00FF): std.process
  // reads them as bytes (`run_bytes`), or refuses them as text
  _Bool text = utf8_valid(ob ? ob : "", on) == on && utf8_valid(eb ? eb : "", en) == en;
  List *l = strata_list_new(text ? 3 : 4);
  l = append(l, (int64_t)(intptr_t)str_c(cbuf));
  l = append(l, (int64_t)(intptr_t)(text ? str_from(ob ? ob : "", (int64_t)on) : str_of_bytes(ob, on)));
  l = append(l, (int64_t)(intptr_t)(text ? str_from(eb ? eb : "", (int64_t)en) : str_of_bytes(eb, en)));
  if (!text) l = append(l, (int64_t)(intptr_t)str_c("bytes"));
  free(ob);
  free(eb);
  return l;
}

#endif  // STRATA_WASM

#ifdef STRATA_WASM
void strata_memory_start(_Bool check);

// A module's start, before the host calls what it exports (the loader
// `derive TypeScript` writes calls it once).
void strata_lib_init(void) {
  strata_memory_start(0);
  set_threaded(0);
}

// A string an export returned, freed by the host.
void strata_string_free(char *p) { free(p); }
#endif

// ---- strings ----
//
// The string built-ins. Strings are UTF-8, and these index them by
// character (code point). What depends on Unicode's tables (case mappings,
// `is_alpha`) takes a table the compiler passes (codegen's `unicode_table`).
//
// core.rt (core/rt.strata) replaces these when it is linked in
// (`STRATA_CORE_RT`).

#ifndef STRATA_CORE_RT
// A character in UTF-8 at `o`: how many bytes it took.
static int utf8_put(int32_t c, char *o) {
  if (c < 0x80) return o[0] = (char)c, 1;
  if (c < 0x800) return o[0] = (char)(0xC0 | (c >> 6)), o[1] = (char)(0x80 | (c & 0x3F)), 2;
  if (c < 0x10000) return o[0] = (char)(0xE0 | (c >> 12)), o[1] = (char)(0x80 | ((c >> 6) & 0x3F)), o[2] = (char)(0x80 | (c & 0x3F)), 3;
  o[0] = (char)(0xF0 | (c >> 18)), o[1] = (char)(0x80 | ((c >> 12) & 0x3F)), o[2] = (char)(0x80 | ((c >> 6) & 0x3F)), o[3] = (char)(0x80 | (c & 0x3F));
  return 4;
}
#endif

#ifndef STRATA_CORE_RT
// The character at byte `i` (valid UTF-8), and its length in bytes.
static int32_t utf8_at(Str *s, int64_t i, int *n) {
  unsigned char c = (unsigned char)s->bytes[i];
  if (c < 0x80) return *n = 1, c;
  if (c < 0xE0) return *n = 2, ((c & 0x1F) << 6) | (s->bytes[i + 1] & 0x3F);
  if (c < 0xF0) return *n = 3, ((c & 0x0F) << 12) | ((s->bytes[i + 1] & 0x3F) << 6) | (s->bytes[i + 2] & 0x3F);
  return *n = 4, ((c & 0x07) << 18) | ((s->bytes[i + 1] & 0x3F) << 12) | ((s->bytes[i + 2] & 0x3F) << 6) | (s->bytes[i + 3] & 0x3F);
}

// The byte where character `k` starts (the end, past the last one).
static int64_t char_offset(Str *s, int64_t k) {
  int64_t i = 0;
  while (k > 0 && i < s->len) {
    int n;
    utf8_at(s, i, &n);
    i += n;
    k--;
  }
  return i;
}
// Unicode's White_Space.
static int is_space(int32_t c) {
  return (c >= 9 && c <= 13) || c == 32 || c == 0x85 || c == 0xA0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F || c == 0x3000;
}

Str *strata_str_trim(Str *s) {
  int64_t a = 0, b = s->len;
  while (a < b) {
    int n;
    if (!is_space(utf8_at(s, a, &n))) break;
    a += n;
  }
  while (b > a) {
    int64_t p = b - 1;
    while ((s->bytes[p] & 0xC0) == 0x80) p--;
    int n;
    if (!is_space(utf8_at(s, p, &n))) break;
    b = p;
  }
  return str_from(s->bytes + a, b - a);
}

// Offset `i`, moved back to the start of the character whose bytes it is
// inside.
static int64_t char_start(Str *s, int64_t i) {
  while (i > 0 && i < s->len && ((unsigned char)s->bytes[i] & 0xC0) == 0x80) i--;
  return i;
}

// The bytes from offset `a` to `b`, both clamped to 0..len. An offset inside
// a character's bytes moves back to its start; it is never a fault.
Str *strata_str_byte_slice(Str *s, int64_t a, int64_t b) {
  if (a < 0) a = 0;
  if (b > s->len) b = s->len;
  if (a > s->len) a = s->len;
  a = char_start(s, a);
  b = char_start(s, b);
  if (b <= a) return str_from("", 0);
  return str_from(s->bytes + a, b - a);
}

// Character `k`, or NULL when there is none.
Str *strata_str_at(Str *s, int64_t k) {
  if (k < 0) return NULL;
  int64_t i = char_offset(s, k);
  if (i >= s->len) return NULL;
  int n;
  utf8_at(s, i, &n);
  return str_from(s->bytes + i, n);
}

// `xs[i]` on a string: character `k`, or a fault.
Str *strata_str_at_or_fault(Str *s, int64_t k) {
  Str *c = strata_str_at(s, k);
  if (c) return c;
  char buf[96];
  snprintf(buf, sizeof buf, "index %lld out of range (length %lld)", (long long)k, (long long)strata_str_len(s));
  soft_fault(4, str_c(buf));
  return NO_STR;
}

// Characters `a` to `b`, clamped to the string (as in Python).
Str *strata_str_slice(Str *s, int64_t a, int64_t b) {
  if (a < 0) a = 0;
  if (b <= a) return str_from("", 0);
  int64_t i = char_offset(s, a), j = i;
  for (int64_t k = a; k < b && j < s->len; k++) {
    int n;
    utf8_at(s, j, &n);
    j += n;
  }
  return str_from(s->bytes + i, j - i);
}

// Whether `c` is in a table of ranges (pairs of first and last).
static int in_ranges(int32_t c, const int32_t *r, int64_t n) {
  int64_t lo = 0, hi = n;
  while (lo < hi) {
    int64_t mid = (lo + hi) / 2;
    if (c < r[2 * mid]) hi = mid;
    else if (c > r[2 * mid + 1]) lo = mid + 1;
    else return 1;
  }
  return 0;
}

// The mapping of `c` in a case table (rows of a character and the up to
// three it becomes), or NULL when it maps to itself.
static const int32_t *case_row(int32_t c, const int32_t *t, int64_t n) {
  int64_t lo = 0, hi = n;
  while (lo < hi) {
    int64_t mid = (lo + hi) / 2;
    if (c < t[4 * mid]) hi = mid;
    else if (c > t[4 * mid]) lo = mid + 1;
    else return t + 4 * mid + 1;
  }
  return NULL;
}

// `to_upper` / `to_lower`, with the mappings in `table`. Lowercase `Σ` is
// `ς` at the end of a word: after a cased character (`cased`), and not
// before one.
Str *strata_str_case(Str *s, const int32_t *table, int64_t n, const int32_t *cased, int64_t m, _Bool lower) {
  Str *o = str_alloc(s->len * 3);
  char *p = o->bytes;
  int32_t prev = -1;
  int64_t i = 0;
  while (i < s->len) {
    int k;
    int32_t c = utf8_at(s, i, &k);
    if (lower && c == 0x3A3) {
      int final = prev >= 0 && in_ranges(prev, cased, m);
      if (final && i + k < s->len) {
        int k2;
        final = !in_ranges(utf8_at(s, i + k, &k2), cased, m);
      }
      p += utf8_put(final ? 0x3C2 : 0x3C3, p);
    } else {
      const int32_t *row = case_row(c, table, n);
      if (!row) p += utf8_put(c, p);
      else
        for (int j = 0; j < 3 && row[j]; j++) p += utf8_put(row[j], p);
    }
    prev = c;
    i += k;
  }
  o->len = p - o->bytes;
  return o;
}

// `is_digit` (0), `is_alpha` (1, `ranges` from Unicode's Alphabetic),
// `is_space` (2): not empty, and every character of the class.
_Bool strata_str_is(Str *s, int64_t class, const int32_t *ranges, int64_t n) {
  if (s->len == 0) return 0;
  int64_t i = 0;
  while (i < s->len) {
    int k;
    int32_t c = utf8_at(s, i, &k);
    int ok = class == 0 ? (c >= '0' && c <= '9') : class == 1 ? in_ranges(c, ranges, n) : is_space(c);
    if (!ok) return 0;
    i += k;
  }
  return 1;
}

// A string quoted and escaped, for messages.
static Str *debug_str(Str *s) {
  Str *o = str_alloc(s->len * 10 + 2);
  char *p = o->bytes;
  *p++ = '"';
  for (int64_t i = 0; i < s->len; i++) {
    unsigned char c = (unsigned char)s->bytes[i];
    switch (c) {
    case '"': p += sprintf(p, "\\\""); break;
    case '\\': p += sprintf(p, "\\\\"); break;
    case '\n': p += sprintf(p, "\\n"); break;
    case '\r': p += sprintf(p, "\\r"); break;
    case '\t': p += sprintf(p, "\\t"); break;
    case 0: p += sprintf(p, "\\0"); break;
    default:
      if (c < 0x20 || c == 0x7F) p += sprintf(p, "\\u{%x}", c);
      else *p++ = (char)c;
    }
  }
  *p++ = '"';
  o->len = p - o->bytes;
  return o;
}

int64_t strata_str_ord(Str *s) {
  int n;
  if (s->len > 0) {
    int32_t c = utf8_at(s, 0, &n);
    if (n == s->len) return c;
  }
  soft_fault(4, strata_concat_owned(str_c("ord needs a single character, got "), debug_str(s)));
  return 0;
}

// A string's length in UTF-8 bytes, and its byte `i` (0 to 255): what the
// prelude's `bytes()` and `code_points()` read, in Strata.
int64_t strata_str_byte_len(Str *s) { return s->len; }

int64_t strata_str_byte_at(Str *s, int64_t i) {
  if (i < 0 || i >= s->len) {
    char buf[96];
    snprintf(buf, sizeof buf, "byte %lld out of range (%lld bytes)", (long long)i, (long long)s->len);
    soft_fault(4, str_c(buf));
    return 0;
  }
  return (unsigned char)s->bytes[i];
}

Str *strata_str_chr(int64_t c) {
  if (c < 0 || c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF)) {
    char buf[64];
    snprintf(buf, sizeof buf, "chr: %lld is not a character", (long long)c);
    soft_fault(4, str_c(buf));
    return NO_STR;
  }
  char b[4];
  return str_from(b, utf8_put((int32_t)c, b));
}
#endif

// The byte offset of the first `p` in `s` at or after `from`, or -1: the
// prelude's `str_find_from`, which codegen calls this for. memchr finds each
// place `p`'s first byte is, memcmp compares the rest there.
int64_t strata_str_find(Str *s, Str *p, int64_t from) {
  int64_t n = s->len, m = p->len;
  if (from < 0) from = 0;
  if (from > n - m) return -1;
  if (m == 0) return from;
  const char *b = s->bytes, *end = s->bytes + (n - m) + 1;
  const char *at = b + from;
  char first = p->bytes[0];
  while (at < end) {
    at = memchr(at, first, (size_t)(end - at));
    if (!at) return -1;
    if (memcmp(at + 1, p->bytes + 1, (size_t)(m - 1)) == 0) return at - b;
    at++;
  }
  return -1;
}

#ifndef STRATA_CORE_RT
// `parse_int` of the trimmed string: a sign, then a digit, then digits and
// `_`. False when it isn't a number. A fault when it doesn't fit in 64 bits:
// not supported, parsing a big integer.
static _Bool parse_int_trimmed(Str *t, int64_t *out);

_Bool strata_parse_int(Str *s, int64_t *out) {
  Str *t = strata_str_trim(s);
  _Bool ok = parse_int_trimmed(t, out);
  str_drop(t);
  return ok;
}
#endif

#ifdef STRATA_WASM
// `s` with a NUL after it, in a buffer kept for the next call.
static char *cstr(Str *s) {
  static char *c;
  static size_t cap;
  if ((size_t)s->len + 1 > cap) c = realloc(c, cap = (size_t)s->len + 1);
  memcpy(c, s->bytes, (size_t)s->len);
  c[s->len] = 0;
  return c;
}
#endif

// (the C library's with core.rt too, as `strata_show_float`)
static _Bool parse_float_trimmed(Str *t, double *out);

_Bool strata_parse_float(Str *s, double *out) {
  Str *t = strata_str_trim(s);
  _Bool ok = parse_float_trimmed(t, out);
  str_drop(t);
  return ok;
}

#ifndef STRATA_CORE_RT
static _Bool parse_int_trimmed(Str *t, int64_t *out) {
  int64_t i = 0, n = t->len;
  int neg = 0;
  if (i < n && (t->bytes[i] == '+' || t->bytes[i] == '-')) neg = t->bytes[i++] == '-';
  if (i >= n || t->bytes[i] < '0' || t->bytes[i] > '9') return 0;
  Num v = {1, 0, digits(n / 9 + 2)};
  for (; i < n; i++) {
    char c = t->bytes[i];
    if (c == '_') continue;
    if (c < '0' || c > '9') {
      free(v.d);
      return 0;
    }
    uint64_t carry = (uint64_t)(c - '0');
    for (int64_t k = 0; k < v.n; k++) {
      carry += (uint64_t)v.d[k] * 10;
      v.d[k] = (uint32_t)carry;
      carry >>= 32;
    }
    if (carry) v.d[v.n++] = (uint32_t)carry;
  }
  v.sign = v.n ? (neg ? -1 : 1) : 0;
  *out = int_of(v);
  return 1;
}
#endif

// `parse_float` of the trimmed string: no hex, no `_`. `inf` and `NaN` are
// not finite, so they are not numbers either.
static _Bool parse_float_trimmed(Str *t, double *out) {
  int64_t i = 0, n = t->len, digits = 0;
  const char *b = t->bytes;
  if (i < n && (b[i] == '+' || b[i] == '-')) i++;
  while (i < n && b[i] >= '0' && b[i] <= '9') i++, digits++;
  if (i < n && b[i] == '.') {
    i++;
    while (i < n && b[i] >= '0' && b[i] <= '9') i++, digits++;
  }
  if (digits == 0) return 0;
  if (i < n && (b[i] == 'e' || b[i] == 'E')) {
    i++;
    if (i < n && (b[i] == '+' || b[i] == '-')) i++;
    int64_t e = 0;
    while (i < n && b[i] >= '0' && b[i] <= '9') i++, e++;
    if (e == 0) return 0;
  }
  if (i != n) return 0;
  // the digits without the point, the exponent moved by the digits after it
  char *c = malloc((size_t)n + 32), *o = c;
  int64_t after = 0, exp = 0, k = 0;
  _Bool point = 0;
  if (b[0] == '-') *o++ = '-';
  for (; k < n && b[k] != 'e' && b[k] != 'E'; k++) {
    if (b[k] == '.') point = 1;
    else if (b[k] >= '0' && b[k] <= '9') {
      *o++ = b[k];
      if (point) after++;
    }
  }
  if (k < n) {
    // (the exponent's digits: clamped, past any double's range)
    _Bool minus = b[++k] == '-';
    if (b[k] == '+' || b[k] == '-') k++;
    for (; k < n; k++) exp = exp < 100000000 ? exp * 10 + (b[k] - '0') : exp;
    if (minus) exp = -exp;
  }
  sprintf(o, "e%lld", (long long)(exp - after));
  double x = strtod(c, NULL);
  free(c);
  if (!isfinite(x)) return 0;
  *out = x;
  return 1;
}

// ---- f-string format specs ----
//
// `strata_format` is core.fmt's when core.rt is linked in (`STRATA_CORE_RT`).

// A float with `p` decimals, by the C library, with core.rt too, as
// `strata_show_float`.
Str *strata_show_float_fixed(double x, int64_t p) {
  // (a double has at most 309 digits before its point)
  if (p < 0 || p > 2147483647 - 400) strata_fault(6, str_c("a float's precision is more digits than C can print"));
  int n = snprintf(NULL, 0, "%.*f", (int)p, x);
  char *tmp = n < 0 ? NULL : malloc((size_t)n + 1);
  if (!tmp) strata_fault(6, str_c("out of memory"));
  snprintf(tmp, (size_t)n + 1, "%.*f", (int)p, x);
  // the locale's point (one byte or more) written as `.`
  int len = 0;
  for (int i = 0; i < n; i++) {
    if ((tmp[i] >= '0' && tmp[i] <= '9') || (i == 0 && tmp[i] == '-')) tmp[len++] = tmp[i];
    else if (len == 0 || tmp[len - 1] != '.') tmp[len++] = '.';
  }
  Str *s = str_from(tmp, len);
  free(tmp);
  return s;
}

#ifndef STRATA_CORE_RT
// `body` padded to `width` characters: `fill` and `align` (`<`, `>`, `^`, or
// 0 for the default: numbers right, the rest left), `+` for a number's sign,
// `0` to pad a number with zeros after its sign.
// `body` is handed over.
Str *strata_format(Str *body, _Bool numeric, int32_t fill, int32_t align, _Bool plus, _Bool zero, int64_t width) {
  if (plus && !(body->len > 0 && body->bytes[0] == '-')) body = strata_concat_owned(str_c("+"), body);
  int64_t n = strata_str_len(body);
  if (n >= width) return body;
  int64_t pad = width - n;
  if (zero && align == 0) {
    int sign = body->len > 0 && (body->bytes[0] == '+' || body->bytes[0] == '-');
    Str *o = str_alloc(body->len + pad);
    memcpy(o->bytes, body->bytes, (size_t)sign);
    memset(o->bytes + sign, '0', (size_t)pad);
    memcpy(o->bytes + sign + pad, body->bytes + sign, (size_t)(body->len - sign));
    str_drop(body);
    return o;
  }
  char f[4];
  int fl = utf8_put(fill, f);
  if (align == 0) align = numeric ? '>' : '<';
  int64_t left = align == '<' ? 0 : align == '>' ? pad : pad / 2, right = pad - left;
  Str *o = str_alloc(body->len + pad * fl);
  char *p = o->bytes;
  for (int64_t i = 0; i < left; i++) memcpy(p, f, (size_t)fl), p += fl;
  memcpy(p, body->bytes, (size_t)body->len), p += body->len;
  for (int64_t i = 0; i < right; i++) memcpy(p, f, (size_t)fl), p += fl;
  str_drop(body);
  return o;
}
#endif

#ifndef STRATA_WASM  // (not in a WebAssembly module: runtime/wasm.h)
// ---- `extern python` and `extern ts`: a worker process each ----
//
// std.python calls Python functions through one worker process for the whole
// program: `PYTHON -c DRIVER PATH` (the driver below), started on the first
// call, speaking JSON lines over its standard input and output: a request
// `{"module": m, "function": f, "args": [...]}`, a reply `{"ok": value}`,
// `{"error": {"type", "message", "traceback"}}` (an exception), or
// `{"unencodable": message}` (a result with no JSON form: a set, a NaN).
// std.ts does the same with `node -e DRIVER PATH` (`bun -e`, `deno eval`)
// and the JavaScript driver below it.
// Calls from several tasks (threads) take turns (the worker's `lock`): one
// request and its reply at a time. A worker that ends (killed, `os._exit`,
// a crash) fails the call it was answering (`{"failed": message}`, made
// here) and the next call starts a new one. Its standard error is the
// program's (what the code prints goes there: the drivers point standard
// output at it, keeping the real one for replies). A worker ends when this
// process does (its input closes).
static const char *py_driver =
  "import sys, json, importlib, traceback\n"
  "out = sys.stdout\n"
  "sys.stdout = sys.stderr\n"
  "for p in reversed([x for x in sys.argv[1].split(':') if x] if len(sys.argv) > 1 else []):\n"
  "    sys.path.insert(0, p)\n"
  "while True:\n"
  "    line = sys.stdin.readline()\n"
  "    if not line:\n"
  "        break\n"
  "    try:\n"
  "        req = json.loads(line)\n"
  "        f = getattr(importlib.import_module(req['module']), req['function'])\n"
  "        result = f(*req['args'])\n"
  "    except (KeyboardInterrupt, SystemExit):\n"
  "        raise\n"
  "    except BaseException as e:\n"
  "        reply = json.dumps({'error': {'type': type(e).__name__, 'message': str(e), 'traceback': traceback.format_exc()}})\n"
  "    else:\n"
  "        try:\n"
  "            reply = json.dumps({'ok': result}, allow_nan=False)\n"
  "        except (TypeError, ValueError, RecursionError) as e:\n"
  "            reply = json.dumps({'unencodable': str(e)})\n"
  "    out.write(reply + '\\n')\n"
  "    out.flush()\n";


// The TypeScript driver: modules found in the `:`-separated folders of its
// argument (`m`, `m.ts`, `m.mts`, `m.js`, `m.mjs`, else a package in their
// `node_modules`), each imported once; a promise is awaited; requests
// answered in order.
static const char *ts_driver =
  "(async () => {\n"
  "const fs = await import('node:fs'), url = await import('node:url'), pth = await import('node:path'), mod = await import('node:module');\n"
  "const arg = globalThis.Deno ? Deno.args[0] : process.argv[1];\n"
  "const dirs = (arg || '').split(':').filter(x => x);\n"
  "process.stdout.write = process.stderr.write.bind(process.stderr);\n"
  "console.log = console.info = console.debug = console.error;\n"
  "const find = (m) => {\n"
  "  for (const d of dirs) for (const e of ['', '.ts', '.mts', '.js', '.mjs']) {\n"
  "    const f = pth.resolve(d, m + e);\n"
  "    if (fs.existsSync(f) && fs.statSync(f).isFile()) return url.pathToFileURL(f).href;\n"
  "  }\n"
  "  for (const d of dirs) { try { return url.pathToFileURL(mod.createRequire(pth.join(d, 'x.js')).resolve(m)).href; } catch (e) {} }\n"
  "  return m;\n"
  "};\n"
  "const loaded = new Map();\n"
  "const load = (m) => { if (!loaded.has(m)) loaded.set(m, import(find(m))); return loaded.get(m); };\n"
  "const send = (o) => { let s; try { s = JSON.stringify(o); } catch (e) { s = JSON.stringify({unencodable: String(e && e.message || e)}); } fs.writeSync(1, s + '\\n'); };\n"
  "const handle = async (line) => {\n"
  "  try {\n"
  "    const req = JSON.parse(line);\n"
  "    const m = await load(req.module);\n"
  "    const f = m[req.function];\n"
  "    if (typeof f !== 'function') throw new TypeError('module `' + req.module + '` has no function `' + req.function + '`');\n"
  "    let r = await f(...req.args);\n"
  "    if (r === undefined) r = null;\n"
  "    if (typeof r === 'number' && !Number.isFinite(r)) return send({unencodable: String(r) + ' is not a JSON number'});\n"
  "    send({ok: r});\n"
  "  } catch (e) {\n"
  "    const err = e instanceof Error;\n"
  "    send({error: {type: err ? e.name : typeof e, message: err ? e.message : String(e), traceback: err && e.stack ? String(e.stack) : ''}});\n"
  "  }\n"
  "};\n"
  "let buf = '', chain = Promise.resolve();\n"
  "process.stdin.setEncoding('utf8');\n"
  "process.stdin.on('data', (d) => {\n"
  "  buf += d;\n"
  "  let i;\n"
  "  while ((i = buf.indexOf('\\n')) >= 0) { const l = buf.slice(0, i); buf = buf.slice(i + 1); chain = chain.then(() => handle(l)); }\n"
  "});\n"
  "})();\n";

// A worker process: its pipes, what was read and not yet handed back, and
// the language named in its messages.
typedef struct {
  const char *lang;
  pthread_mutex_t lock;
  pid_t pid;
  int to, from;
  char *buf;
  size_t len, cap;
} Worker;

static Worker py_worker = {"Python", PTHREAD_MUTEX_INITIALIZER, -1, -1, -1, NULL, 0, 0};
static Worker ts_worker = {"TypeScript", PTHREAD_MUTEX_INITIALIZER, -1, -1, -1, NULL, 0, 0};
// (the reply handed back: each thread's own, kept until its next call, so
// the caller copies it after the lock is let go)
static __thread char *py_reply = NULL;

static const char *py_give(const char *s) {
  free(py_reply);
  py_reply = strdup(s);
  return py_reply;
}

// `{"failed": "MESSAGE"}`, the message escaped as JSON.
static const char *py_failed(const char *why) {
  char esc[2600];
  size_t k = 0;
  for (const char *p = why; *p && k < sizeof esc - 8; p++) {
    unsigned char c = (unsigned char)*p;
    if (c == '"' || c == '\\') esc[k++] = '\\', esc[k++] = (char)c;
    else if (c == '\n') esc[k++] = '\\', esc[k++] = 'n';
    else if (c < 0x20) k += (size_t)snprintf(esc + k, 7, "\\u%04x", c);
    else esc[k++] = (char)c;
  }
  esc[k] = 0;
  char *out = malloc(k + 16);
  snprintf(out, k + 16, "{\"failed\":\"%s\"}", esc);
  free(py_reply);
  py_reply = out;
  return py_reply;
}

// The worker gone: its pipes closed, the process reaped; how it ended, in
// `why`.
static void worker_stop(Worker *w, char *why, size_t n) {
  if (w->to >= 0) close(w->to);
  if (w->from >= 0) close(w->from);
  w->to = w->from = -1;
  w->len = 0;
  snprintf(why, n, "the %s worker ended", w->lang);
  if (w->pid > 0) {
    int st = 0;
    if (waitpid(w->pid, &st, 0) == w->pid) {
      if (WIFEXITED(st)) snprintf(why, n, "the %s worker ended (exit code %d)", w->lang, WEXITSTATUS(st));
      else if (WIFSIGNALED(st)) snprintf(why, n, "the %s worker was killed (signal %d)", w->lang, WTERMSIG(st));
    }
  }
  w->pid = -1;
}

static int worker_start(Worker *w, char *const argv[], char *why, size_t n) {
  int in[2], out[2];
  if (cloexec_pipe(in) != 0) return snprintf(why, n, "can't start the %s worker: %s", w->lang, strerror(errno)), -1;
  if (cloexec_pipe(out) != 0) {
    snprintf(why, n, "can't start the %s worker: %s", w->lang, strerror(errno));
    close(in[0]);
    close(in[1]);
    return -1;
  }
  // (only its standard input, output and error: see `strata_host_run`)
  posix_spawnattr_t at;
  posix_spawnattr_init(&at);
#ifdef POSIX_SPAWN_CLOEXEC_DEFAULT
  posix_spawnattr_setflags(&at, POSIX_SPAWN_CLOEXEC_DEFAULT);
#endif
  posix_spawn_file_actions_t fa;
  posix_spawn_file_actions_init(&fa);
  posix_spawn_file_actions_adddup2(&fa, in[0], 0);
  posix_spawn_file_actions_adddup2(&fa, out[1], 1);
#ifdef __APPLE__
  posix_spawn_file_actions_addinherit_np(&fa, 2);
#endif
  extern char **environ;
  pid_t pid;
  int e = posix_spawnp(&pid, argv[0], &fa, &at, argv, environ);
  posix_spawn_file_actions_destroy(&fa);
  posix_spawnattr_destroy(&at);
  close(in[0]);
  close(out[1]);
  if (e != 0) {
    close(in[1]);
    close(out[0]);
    snprintf(why, n, "can't start `%s`: %s", argv[0], strerror(e));
    return -1;
  }
#ifdef F_SETNOSIGPIPE
  // (a worker that died breaks its pipe: writing fails with EPIPE, no SIGPIPE)
  fcntl(in[1], F_SETNOSIGPIPE, 1);
#endif
  w->pid = pid;
  w->to = in[1];
  w->from = out[0];
  w->len = 0;
  return 0;
}

// Sends `request` (one line of JSON) to the worker, started first with
// `argv` if there is none, and gives its reply line, or `{"failed":
// message}`.
static const char *worker_call(Worker *w, char *const argv[], const char *request) {
  pthread_mutex_lock(&w->lock);
  char why[700];
  if (w->pid < 0 && worker_start(w, argv, why, sizeof why) != 0) {
    pthread_mutex_unlock(&w->lock);
    return py_failed(why);
  }
  size_t len = strlen(request), sent = 0;
  _Bool ok = 1;
  while (ok && sent <= len) {
    // (the request, then its newline)
    const char *p = sent < len ? request + sent : "\n";
    size_t m = sent < len ? len - sent : 1;
    ssize_t r = write(w->to, p, m);
    if (r < 0 && errno == EINTR) continue;
    if (r <= 0) ok = 0;
    else sent += (size_t)r;
  }
  if (!ok) {
    worker_stop(w, why, sizeof why);
    pthread_mutex_unlock(&w->lock);
    return py_failed(why);
  }
  for (;;) {
    char *nl = w->len ? memchr(w->buf, '\n', w->len) : NULL;
    if (nl) {
      size_t k = (size_t)(nl - w->buf);
      w->buf[k] = 0;
      const char *r = py_give(w->buf);
      memmove(w->buf, nl + 1, w->len - k - 1);
      w->len -= k + 1;
      pthread_mutex_unlock(&w->lock);
      return r;
    }
    if (w->cap - w->len < 4096) {
      w->cap = w->cap ? w->cap * 2 : 65536;
      w->buf = realloc(w->buf, w->cap);
    }
    ssize_t r = read(w->from, w->buf + w->len, w->cap - w->len - 1);
    if (r < 0 && errno == EINTR) continue;
    if (r <= 0) {
      worker_stop(w, why, sizeof why);
      pthread_mutex_unlock(&w->lock);
      return py_failed(why);
    }
    w->len += (size_t)r;
  }
}

// std.python's call: the worker runs `python` with the module folders
// `path` (`:`-separated).
const char *python_worker_call(const char *python, const char *path, const char *request) {
  char *argv[] = {(char *)python, "-c", (char *)py_driver, (char *)path, NULL};
  return worker_call(&py_worker, argv, request);
}

// std.ts's call: the worker runs `node -e DRIVER PATH` (`bun` the same way,
// `deno eval DRIVER PATH`).
const char *ts_worker_call(const char *node, const char *path, const char *request) {
  const char *base = strrchr(node, '/');
  base = base ? base + 1 : node;
  char *argv[] = {(char *)node, strcmp(base, "deno") == 0 ? "eval" : "-e", (char *)ts_driver, (char *)path, NULL};
  return worker_call(&ts_worker, argv, request);
}

// ---- `extern rust`: a library made by cargo ----
//
// std.rust calls the C functions of the library cargo made from the
// package's crates (compiler/cargo): linked into a built executable, found
// with `dlsym`; under `strata run` and `test`, the shared library, loaded on
// the first call and kept:
// each takes its arguments as a JSON array and gives its reply, freed by
// the library's `strata_rust_free` once copied. Calls aren't serialized.
static pthread_mutex_t rust_lock = PTHREAD_MUTEX_INITIALIZER;
static void *rust_handle = NULL;
static char *rust_path = NULL;

const char *rust_library_call(const char *library, const char *symbol, const char *args) {
  pthread_mutex_lock(&rust_lock);
  // (a built executable has the library linked in: its functions are the
  // program's own. Under `strata run` it is loaded from `library`.)
  if (!rust_handle && dlsym(RTLD_DEFAULT, "strata_rust_free")) {
    rust_handle = RTLD_DEFAULT;
    rust_path = strdup(library);
  }
  if (!rust_handle || (rust_handle != RTLD_DEFAULT && strcmp(rust_path, library) != 0)) {
    void *h = dlopen(library, RTLD_NOW | RTLD_LOCAL);
    if (!h) {
      char why[1200];
      const char *e = dlerror();
      snprintf(why, sizeof why, "can't load the Rust library (`strata run` and `strata build` make it with cargo): %s", e ? e : library);
      pthread_mutex_unlock(&rust_lock);
      return py_failed(why);
    }
    rust_handle = h;
    free(rust_path);
    rust_path = strdup(library);
  }
  char *(*f)(const char *) = (char *(*)(const char *))dlsym(rust_handle, symbol);
  void (*release)(char *) = (void (*)(char *))dlsym(rust_handle, "strata_rust_free");
  pthread_mutex_unlock(&rust_lock);
  if (!f || !release) {
    char why[700];
    snprintf(why, sizeof why, "the Rust library has no `%s`: it was made before this declaration (`strata run` and `strata build` make it again)", symbol);
    return py_failed(why);
  }
  char *r = f(args);
  const char *out = py_give(r ? r : "{\"failed\":\"the Rust function gave no reply\"}");
  if (r) release(r);
  return out;
}

// ---- sockets (std.net) ----
//
// TCP connections for std.net, called through `extern c`. A connection or
// listener is a slot in a table, named by a 64-bit handle (its index and a
// generation), so a handle used after `close` finds nothing and fails
// instead of reaching a reused descriptor. Every socket is non-blocking:
// an operation that would wait polls first (`wait_fd`), together with the
// thread's wake pipe when the thread can be cancelled, so a task blocked in
// a read, write, connect or accept stops when it is cancelled. A cancelled
// read has consumed nothing. A cancelled write or connect may have sent part
// of its bytes, so it marks the socket broken: every later operation on it
// fails. Each call leaves its outcome in `net_status` / `net_msg`, read by
// `std_net_status` and `std_net_message`; text results live in a
// buffer per thread until its next call.

#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <sys/socket.h>

enum { NET_OK = 0, NET_END = 1, NET_CANCELLED = 2, NET_FAILED = 3, NET_NOT_TEXT = 4, NET_CLOSED = 5, NET_TOO_LONG = 6, NET_BROKEN = 7 };

typedef struct NetSlot {
  int fd;            // -1: free
  uint32_t gen;      // bumped at each close
  _Bool broken;      // an operation on it was cancelled half-way
  char *in;          // bytes received, not read yet
  size_t in_len, in_cap;
  void *tls;         // Secure Transport's context, once `std_net_tls` started TLS
  short want;        // what TLS waited for last: POLLIN or POLLOUT
} NetSlot;

static pthread_mutex_t net_lock = PTHREAD_MUTEX_INITIALIZER;
static NetSlot **net_slots;  // never freed, so a slot pointer stays valid
static size_t net_count, net_cap;

// (each task's own: `NetState`)
static NetState *net_state(void) {
  Context *c = CUR;
  if (!c->net) {
    c->net = calloc(1, sizeof(NetState));
    if (!c->net) abort();
  }
  return c->net;
}
#define net_status (net_state()->status)
#define net_msg (net_state()->msg)
#define net_reply (net_state()->reply)
#define net_bytes (net_state()->bytes)
#define net_bytes_len (net_state()->bytes_len)
#define net_bytes_cap (net_state()->bytes_cap)

static void net_fail(int status, const char *what) {
  net_status = status;
  snprintf(net_msg, sizeof net_msg, "%s", what);
}

static void net_errno(const char *what) {
  net_status = NET_FAILED;
  snprintf(net_msg, sizeof net_msg, "%s: %s", what, strerror(errno));
}

static const char *net_give(const char *s, size_t n) {
  free(net_reply);
  net_reply = malloc(n + 1);
  memcpy(net_reply, s, n);
  net_reply[n] = 0;
  return net_reply;
}

static uint64_t net_add(int fd) {
  pthread_mutex_lock(&net_lock);
  size_t i = 0;
  while (i < net_count && net_slots[i]->fd >= 0) i++;
  if (i == net_count) {
    if (net_count == net_cap) {
      net_cap = net_cap ? net_cap * 2 : 16;
      net_slots = realloc(net_slots, net_cap * sizeof *net_slots);
    }
    net_slots[i] = calloc(1, sizeof(NetSlot));
    net_count++;
  }
  NetSlot *s = net_slots[i];
  s->fd = fd;
  s->broken = 0;
  s->in_len = 0;
  s->tls = NULL;
  uint64_t h = ((uint64_t)s->gen << 32) | (uint64_t)(i + 1);
  pthread_mutex_unlock(&net_lock);
  return h;
}

// The slot `h` names, or NULL (closed, or never made) with the status set.
static NetSlot *net_get(uint64_t h) {
  size_t i = (size_t)(h & 0xffffffffu);
  uint32_t gen = (uint32_t)(h >> 32);
  NetSlot *s = NULL;
  pthread_mutex_lock(&net_lock);
  if (i >= 1 && i <= net_count && net_slots[i - 1]->fd >= 0 && net_slots[i - 1]->gen == gen) s = net_slots[i - 1];
  pthread_mutex_unlock(&net_lock);
  if (!s) net_fail(NET_CLOSED, "the connection is closed");
  else if (s->broken) {
    net_fail(NET_BROKEN, "an operation on this connection was cancelled half-way");
    return NULL;
  } else
    net_status = NET_OK;
  return s;
}

static void net_setup(int fd) {
  fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
  fcntl(fd, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#endif
}

// Wait until `fd` is ready for `events` (or failed: the call after says
// which): 1; or until this thread is cancelled: 0. A thread nothing can
// cancel just polls.
static _Bool wait_fd(int fd, short events) { return park_fd(fd, events); }

// A name looked up on a helper thread (`strata_blocking`).
typedef struct {
  const char *host, *port;
  struct addrinfo *hints, *res;
  int err;
} LookupJob;

static void lookup_job(void *arg) {
  LookupJob *j = arg;
  j->err = getaddrinfo(j->host, j->port, j->hints, &j->res);
}

// A connection to `host` (a name or an address) on `port`, or 0. Looking
// the name up waits without seeing a cancellation (getaddrinfo); connecting
// sees it.
uint64_t std_net_connect(const char *host, int32_t port) {
  char ps[16];
  snprintf(ps, sizeof ps, "%d", port);
  struct addrinfo hints = {0}, *res = NULL;
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  LookupJob lj = {host, ps, &hints, NULL, 0};
  strata_blocking(lookup_job, &lj);
  res = lj.res;
  int e = lj.err;
  if (e != 0) {
    net_status = NET_FAILED;
    snprintf(net_msg, sizeof net_msg, "%s: %s", host, gai_strerror(e));
    return 0;
  }
  net_fail(NET_FAILED, "no address");
  for (struct addrinfo *a = res; a; a = a->ai_next) {
    int fd = socket(a->ai_family, a->ai_socktype, a->ai_protocol);
    if (fd < 0) {
      net_errno("socket");
      continue;
    }
    net_setup(fd);
    if (connect(fd, a->ai_addr, a->ai_addrlen) != 0) {
      if (errno != EINPROGRESS) {
        net_errno("connect");
        close(fd);
        continue;
      }
      if (!wait_fd(fd, POLLOUT)) {
        close(fd);
        freeaddrinfo(res);
        net_fail(NET_CANCELLED, "cancelled");
        return 0;
      }
      int err = 0;
      socklen_t el = sizeof err;
      getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &el);
      if (err != 0) {
        errno = err;
        net_errno("connect");
        close(fd);
        continue;
      }
    }
    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    freeaddrinfo(res);
    net_status = NET_OK;
    return net_add(fd);
  }
  freeaddrinfo(res);
  return 0;
}

// A listener on `host`'s address and `port` (0: one the system picks), or 0.
uint64_t std_net_listen(const char *host, int32_t port, int32_t backlog) {
  char ps[16];
  snprintf(ps, sizeof ps, "%d", port);
  struct addrinfo hints = {0}, *res = NULL;
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_flags = AI_PASSIVE;
  int e = getaddrinfo(*host ? host : NULL, ps, &hints, &res);
  if (e != 0) {
    net_status = NET_FAILED;
    snprintf(net_msg, sizeof net_msg, "%s: %s", host, gai_strerror(e));
    return 0;
  }
  net_fail(NET_FAILED, "no address");
  for (struct addrinfo *a = res; a; a = a->ai_next) {
    int fd = socket(a->ai_family, a->ai_socktype, a->ai_protocol);
    if (fd < 0) {
      net_errno("socket");
      continue;
    }
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    if (bind(fd, a->ai_addr, a->ai_addrlen) != 0) {
      net_errno("bind");
      close(fd);
      continue;
    }
    if (listen(fd, backlog) != 0) {
      net_errno("listen");
      close(fd);
      continue;
    }
    net_setup(fd);
    freeaddrinfo(res);
    net_status = NET_OK;
    return net_add(fd);
  }
  freeaddrinfo(res);
  return 0;
}

// The next connection a listener receives, or 0.
uint64_t std_net_accept(uint64_t h) {
  NetSlot *s = net_get(h);
  if (!s) return 0;
  for (;;) {
    int fd = accept(s->fd, NULL, NULL);
    if (fd >= 0) {
      net_setup(fd);
      int one = 1;
      setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
      net_status = NET_OK;
      return net_add(fd);
    }
    if (errno == EINTR || errno == ECONNABORTED) continue;
    if (errno != EAGAIN && errno != EWOULDBLOCK) {
      net_errno("accept");
      return 0;
    }
    if (!wait_fd(s->fd, POLLIN)) {
      net_fail(NET_CANCELLED, "cancelled");
      return 0;
    }
  }
}

// The local port of a socket (a listener's on port 0: the one picked), or -1.
int32_t std_net_local_port(uint64_t h) {
  NetSlot *s = net_get(h);
  if (!s) return -1;
  struct sockaddr_storage a;
  socklen_t l = sizeof a;
  if (getsockname(s->fd, (struct sockaddr *)&a, &l) != 0) {
    net_errno("getsockname");
    return -1;
  }
  if (a.ss_family == AF_INET) return ntohs(((struct sockaddr_in *)&a)->sin_port);
  if (a.ss_family == AF_INET6) return ntohs(((struct sockaddr_in6 *)&a)->sin6_port);
  return -1;
}

// The address of the other end, `address:port`, or NULL.
const char *std_net_peer(uint64_t h) {
  NetSlot *s = net_get(h);
  if (!s) return "";
  struct sockaddr_storage a;
  socklen_t l = sizeof a;
  if (getpeername(s->fd, (struct sockaddr *)&a, &l) != 0) {
    net_errno("getpeername");
    return "";
  }
  char ip[INET6_ADDRSTRLEN] = "?", out[INET6_ADDRSTRLEN + 16];
  int port = 0;
  if (a.ss_family == AF_INET) {
    inet_ntop(AF_INET, &((struct sockaddr_in *)&a)->sin_addr, ip, sizeof ip);
    port = ntohs(((struct sockaddr_in *)&a)->sin_port);
    snprintf(out, sizeof out, "%s:%d", ip, port);
  } else {
    inet_ntop(AF_INET6, &((struct sockaddr_in6 *)&a)->sin6_addr, ip, sizeof ip);
    port = ntohs(((struct sockaddr_in6 *)&a)->sin6_port);
    snprintf(out, sizeof out, "[%s]:%d", ip, port);
  }
  return net_give(out, strlen(out));
}


// ---- TLS (macOS: Secure Transport, loaded at the first use) ----
//
// The system's TLS, loaded with dlopen so that programs that don't use it
// don't link Security.framework. Secure Transport checks the server's
// certificate against the system's roots and its name. It speaks up to
// TLS 1.2. Elsewhere TLS fails with a message (not built: OpenSSL's libssl
// the same way).

#include <dlfcn.h>

enum { SSL_WOULD_BLOCK = -9803, SSL_CLOSED_GRACEFUL = -9805, SSL_CLOSED_ABORT = -9806, SSL_CLOSED_NO_NOTIFY = -9816 };
typedef int32_t (*SslIo)(const void *conn, void *data, size_t *len);
static struct {
  _Bool tried, ok;
  void *(*create)(void *alloc, int side, int type);
  int32_t (*set_io)(void *ctx, SslIo rd, SslIo wr);
  int32_t (*set_conn)(void *ctx, const void *conn);
  int32_t (*set_name)(void *ctx, const char *name, size_t len);
  int32_t (*handshake)(void *ctx);
  int32_t (*read)(void *ctx, void *data, size_t len, size_t *done);
  int32_t (*write)(void *ctx, const void *data, size_t len, size_t *done);
  int32_t (*close)(void *ctx);
  void (*release)(const void *cf);
} st;
static pthread_mutex_t st_lock = PTHREAD_MUTEX_INITIALIZER;

static _Bool tls_load(void) {
  pthread_mutex_lock(&st_lock);
  if (!st.tried) {
    st.tried = 1;
#ifdef __APPLE__
    void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
    void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
    if (sec && cf) {
      st.create = (void *(*)(void *, int, int))dlsym(sec, "SSLCreateContext");
      st.set_io = (int32_t (*)(void *, SslIo, SslIo))dlsym(sec, "SSLSetIOFuncs");
      st.set_conn = (int32_t (*)(void *, const void *))dlsym(sec, "SSLSetConnection");
      st.set_name = (int32_t (*)(void *, const char *, size_t))dlsym(sec, "SSLSetPeerDomainName");
      st.handshake = (int32_t (*)(void *))dlsym(sec, "SSLHandshake");
      st.read = (int32_t (*)(void *, void *, size_t, size_t *))dlsym(sec, "SSLRead");
      st.write = (int32_t (*)(void *, const void *, size_t, size_t *))dlsym(sec, "SSLWrite");
      st.close = (int32_t (*)(void *))dlsym(sec, "SSLClose");
      st.release = (void (*)(const void *))dlsym(cf, "CFRelease");
      st.ok = st.create && st.set_io && st.set_conn && st.set_name && st.handshake && st.read && st.write && st.close && st.release;
    }
#endif
  }
  pthread_mutex_unlock(&st_lock);
  return st.ok;
}

// Secure Transport's reads and writes, on the slot's non-blocking socket.
static int32_t tls_recv(const void *conn, void *data, size_t *len) {
  NetSlot *s = (NetSlot *)conn;
  size_t want = *len, got = 0;
  while (got < want) {
    ssize_t r = recv(s->fd, (char *)data + got, want - got, 0);
    if (r > 0) {
      got += (size_t)r;
      continue;
    }
    if (r == 0) {
      *len = got;
      return SSL_CLOSED_GRACEFUL;
    }
    if (errno == EINTR) continue;
    *len = got;
    if (errno == EAGAIN || errno == EWOULDBLOCK) {
      s->want = POLLIN;
      return SSL_WOULD_BLOCK;
    }
    return SSL_CLOSED_ABORT;
  }
  *len = got;
  return 0;
}

static int32_t tls_send(const void *conn, void *data, size_t *len) {
  NetSlot *s = (NetSlot *)conn;
  size_t want = *len, sent = 0;
  while (sent < want) {
#ifdef MSG_NOSIGNAL
    ssize_t w = send(s->fd, (char *)data + sent, want - sent, MSG_NOSIGNAL);
#else
    ssize_t w = send(s->fd, (char *)data + sent, want - sent, 0);
#endif
    if (w >= 0) {
      sent += (size_t)w;
      continue;
    }
    if (errno == EINTR) continue;
    *len = sent;
    if (errno == EAGAIN || errno == EWOULDBLOCK) {
      s->want = POLLOUT;
      return SSL_WOULD_BLOCK;
    }
    return SSL_CLOSED_ABORT;
  }
  *len = sent;
  return 0;
}

static void tls_failed(int32_t e) {
  const char *why = e == -9807 ? "the server's certificate chain isn't trusted"
                  : e == -9813 ? "the server's certificate has no trusted root"
                  : e == -9814 ? "the server's certificate has expired"
                  : e == -9843 ? "the server's certificate is for another name"
                  : e == SSL_CLOSED_GRACEFUL || e == SSL_CLOSED_ABORT ? "the server closed the connection"
                  : NULL;
  net_status = NET_FAILED;
  if (why) snprintf(net_msg, sizeof net_msg, "TLS: %s", why);
  else snprintf(net_msg, sizeof net_msg, "TLS failed (Secure Transport error %d)", (int)e);
}

// Starts TLS on a connection, as a client of `host` (the name its
// certificate must hold): 1, or 0 with the status set. A cancelled
// handshake leaves the connection broken.
_Bool std_net_tls(uint64_t h, const char *host) {
  NetSlot *s = net_get(h);
  if (!s) return 0;
  if (s->tls) {
    net_fail(NET_FAILED, "TLS is already on");
    return 0;
  }
  if (!tls_load()) {
    net_fail(NET_FAILED, "TLS isn't available on this system");
    return 0;
  }
  void *ctx = st.create(NULL, 1 /* client */, 0 /* stream */);
  if (!ctx) {
    net_fail(NET_FAILED, "TLS: no context");
    return 0;
  }
  st.set_io(ctx, tls_recv, (SslIo)tls_send);
  st.set_conn(ctx, s);
  st.set_name(ctx, host, strlen(host));
  s->tls = ctx;
  for (;;) {
    s->want = POLLIN;
    int32_t e = st.handshake(ctx);
    if (e == 0) break;
    if (e != SSL_WOULD_BLOCK) {
      tls_failed(e);
      s->broken = 1;
      return 0;
    }
    if (!wait_fd(s->fd, s->want)) {
      s->broken = 1;
      net_fail(NET_CANCELLED, "cancelled");
      return 0;
    }
  }
  net_status = NET_OK;
  return 1;
}

// Receive more bytes into the slot's buffer: how many (0 at the end), -1
// failed, -2 cancelled (nothing received).
static ssize_t net_fill(NetSlot *s) {
  if (s->in_cap - s->in_len < 4096) {
    s->in_cap = s->in_cap ? s->in_cap * 2 : 8192;
    s->in = realloc(s->in, s->in_cap);
  }
  while (s->tls) {
    size_t got = 0;
    s->want = POLLIN;
    int32_t e = st.read(s->tls, s->in + s->in_len, s->in_cap - s->in_len, &got);
    s->in_len += got;
    if (got > 0) return (ssize_t)got;
    if (e == SSL_CLOSED_GRACEFUL || e == SSL_CLOSED_NO_NOTIFY) return 0;
    if (e != 0 && e != SSL_WOULD_BLOCK) {
      tls_failed(e);
      return -1;
    }
    if (e == SSL_WOULD_BLOCK && !wait_fd(s->fd, s->want)) {
      net_fail(NET_CANCELLED, "cancelled");
      return -2;
    }
  }
  for (;;) {
    ssize_t r = recv(s->fd, s->in + s->in_len, s->in_cap - s->in_len, 0);
    if (r >= 0) {
      s->in_len += (size_t)r;
      return r;
    }
    if (errno == EINTR) continue;
    if (errno != EAGAIN && errno != EWOULDBLOCK) {
      net_errno("recv");
      return -1;
    }
    if (!wait_fd(s->fd, POLLIN)) {
      net_fail(NET_CANCELLED, "cancelled");
      return -2;
    }
  }
}

static void net_consume(NetSlot *s, size_t n) {
  memmove(s->in, s->in + n, s->in_len - n);
  s->in_len -= n;
}

// How many of the first `n` bytes of `p` are whole UTF-8 characters (a
// character cut at the end is left out), or -1: not UTF-8 text (or a NUL).
static ssize_t utf8_prefix(const unsigned char *p, size_t n) {
  size_t i = 0;
  while (i < n) {
    unsigned char c = p[i];
    size_t k;
    if (c == 0) return -1;
    if (c < 0x80) k = 1;
    else if (c >= 0xc2 && c < 0xe0) k = 2;
    else if (c >= 0xe0 && c < 0xf0) k = 3;
    else if (c >= 0xf0 && c < 0xf5) k = 4;
    else return -1;
    if (i + k > n) return (ssize_t)i;
    for (size_t j = 1; j < k; j++)
      if ((p[i + j] & 0xc0) != 0x80) return -1;
    if (k == 3 && ((c == 0xe0 && p[i + 1] < 0xa0) || (c == 0xed && p[i + 1] >= 0xa0))) return -1;
    if (k == 4 && ((c == 0xf0 && p[i + 1] < 0x90) || (c == 0xf4 && p[i + 1] >= 0x90))) return -1;
    i += k;
  }
  return (ssize_t)i;
}

static const char *net_text(NetSlot *s, size_t n, size_t skip) {
  ssize_t ok = utf8_prefix((unsigned char *)s->in, n);
  if (ok != (ssize_t)n) {
    net_fail(NET_NOT_TEXT, "the bytes received are not UTF-8 text");
    return "";
  }
  const char *r = net_give(s->in, n);
  net_consume(s, n + skip);
  net_status = NET_OK;
  return r;
}

// The next line, without its `\n` or `\r\n`; at the end, what is left
// (status NET_END once nothing is). A line longer than `max` bytes fails.
const char *std_net_read_line(uint64_t h, int64_t max) {
  NetSlot *s = net_get(h);
  if (!s) return "";
  size_t looked = 0;
  for (;;) {
    char *nl = s->in_len > looked ? memchr(s->in + looked, '\n', s->in_len - looked) : NULL;
    if (nl) {
      size_t k = (size_t)(nl - s->in);
      if ((int64_t)k > max) break;
      size_t n = k > 0 && s->in[k - 1] == '\r' ? k - 1 : k;
      return net_text(s, n, k + 1 - n);
    }
    looked = s->in_len;
    if ((int64_t)s->in_len > max) break;
    ssize_t r = net_fill(s);
    if (r < 0) return "";
    if (r == 0) {
      if (s->in_len == 0) {
        net_fail(NET_END, "the end of the stream");
        return "";
      }
      return net_text(s, s->in_len, 0);
    }
  }
  net_status = NET_TOO_LONG;
  snprintf(net_msg, sizeof net_msg, "a line longer than %lld bytes", (long long)max);
  return "";
}

// Some text: what has arrived, up to `max` bytes (waiting for at least one
// character), cut before a character split across reads. "" at the end.
const char *std_net_read_text(uint64_t h, int64_t max) {
  NetSlot *s = net_get(h);
  if (!s) return "";
  for (;;) {
    size_t n = s->in_len < (size_t)max ? s->in_len : (size_t)max;
    ssize_t ok = utf8_prefix((unsigned char *)s->in, n);
    if (ok < 0) {
      net_fail(NET_NOT_TEXT, "the bytes received are not UTF-8 text");
      return "";
    }
    if (ok > 0) return net_text(s, (size_t)ok, 0);
    ssize_t r = net_fill(s);
    if (r < 0) return "";
    if (r == 0) {
      if (s->in_len == 0) return net_give("", 0);
      net_fail(NET_NOT_TEXT, "the stream ends inside a character");
      return "";
    }
  }
}

// Exactly `n` bytes, as text; the end of the stream first fails (status
// NET_END), and leaves what arrived to be read.
const char *std_net_read_exact(uint64_t h, int64_t n) {
  NetSlot *s = net_get(h);
  if (!s) return "";
  while ((int64_t)s->in_len < n) {
    ssize_t r = net_fill(s);
    if (r < 0) return "";
    if (r == 0) {
      net_fail(NET_END, "the stream ended early");
      return "";
    }
  }
  return net_text(s, (size_t)n, 0);
}

// Up to `max` bytes, at least one (0 at the end), into the thread's byte
// buffer (`std_net_byte`); -1 on failure.
int64_t std_net_read_bytes(uint64_t h, int64_t max) {
  NetSlot *s = net_get(h);
  if (!s) return -1;
  if (s->in_len == 0) {
    ssize_t r = net_fill(s);
    if (r < 0) return -1;
  }
  size_t n = s->in_len < (size_t)max ? s->in_len : (size_t)max;
  if (net_bytes_cap < n) {
    net_bytes_cap = n;
    net_bytes = realloc(net_bytes, n);
  }
  memcpy(net_bytes, s->in, n);
  net_bytes_len = n;
  net_consume(s, n);
  return (int64_t)n;
}

// Exactly `n` bytes into the thread's byte buffer: `n`, or -1 (the end of
// the stream first: status NET_END, and what arrived stays to be read).
int64_t std_net_read_exact_bytes(uint64_t h, int64_t n) {
  NetSlot *s = net_get(h);
  if (!s) return -1;
  while ((int64_t)s->in_len < n) {
    ssize_t r = net_fill(s);
    if (r < 0) return -1;
    if (r == 0) {
      net_fail(NET_END, "the stream ended early");
      return -1;
    }
  }
  if (net_bytes_cap < (size_t)n) {
    net_bytes_cap = (size_t)n;
    net_bytes = realloc(net_bytes, net_bytes_cap);
  }
  memcpy(net_bytes, s->in, (size_t)n);
  net_bytes_len = (size_t)n;
  net_consume(s, (size_t)n);
  return n;
}

// Byte `i` of the thread's byte buffer.
uint8_t std_net_byte(int64_t i) {
  return i >= 0 && (size_t)i < net_bytes_len ? net_bytes[i] : 0;
}

// Adds a byte to the thread's byte buffer, for `std_net_write_pushed`.
void std_net_push_byte(uint8_t b) {
  if (net_bytes_len == net_bytes_cap) {
    net_bytes_cap = net_bytes_cap ? net_bytes_cap * 2 : 4096;
    net_bytes = realloc(net_bytes, net_bytes_cap);
  }
  net_bytes[net_bytes_len++] = b;
}

// Empties the thread's byte buffer, before pushing.
void std_net_clear_bytes(void) { net_bytes_len = 0; }

static _Bool net_send(NetSlot *s, const char *p, size_t n) {
  size_t sent = 0;
  while (s->tls) {
    // (a write of what is left, or of nothing: Secure Transport sends what
    // it holds back first)
    size_t w = 0;
    s->want = POLLOUT;
    int32_t e = st.write(s->tls, p + sent, n - sent, &w);
    sent += w;
    if (e == 0 && sent == n) {
      net_status = NET_OK;
      return 1;
    }
    if (e == 0) continue;
    if (e != SSL_WOULD_BLOCK) {
      tls_failed(e);
      return 0;
    }
    if (!wait_fd(s->fd, s->want)) {
      s->broken = 1;
      net_fail(NET_CANCELLED, "cancelled");
      return 0;
    }
  }
  while (!s->tls && sent < n) {
#ifdef MSG_NOSIGNAL
    ssize_t w = send(s->fd, p + sent, n - sent, MSG_NOSIGNAL);
#else
    ssize_t w = send(s->fd, p + sent, n - sent, 0);
#endif
    if (w >= 0) {
      sent += (size_t)w;
      continue;
    }
    if (errno == EINTR) continue;
    if (errno != EAGAIN && errno != EWOULDBLOCK) {
      net_errno("send");
      return 0;
    }
    if (!wait_fd(s->fd, POLLOUT)) {
      if (sent > 0) s->broken = 1;
      net_fail(NET_CANCELLED, "cancelled");
      return 0;
    }
  }
  net_status = NET_OK;
  return 1;
}

// Sends `text` (`n` bytes, borrowed) whole: 1, or 0 with the status set.
_Bool std_net_write(uint64_t h, const char *text, size_t n) {
  NetSlot *s = net_get(h);
  return s && net_send(s, text, n);
}

// Sends the thread's byte buffer whole, and empties it.
_Bool std_net_write_pushed(uint64_t h) {
  NetSlot *s = net_get(h);
  _Bool ok = s && net_send(s, (const char *)net_bytes, net_bytes_len);
  net_bytes_len = 0;
  return ok;
}

// No more writes: the other end reads the end of the stream.
_Bool std_net_shutdown_write(uint64_t h) {
  NetSlot *s = net_get(h);
  if (!s) return 0;
  if (shutdown(s->fd, SHUT_WR) != 0) {
    net_errno("shutdown");
    return 0;
  }
  return 1;
}

// Closes a connection or listener. Closing one already closed does nothing.
void std_net_close(uint64_t h) {
  size_t i = (size_t)(h & 0xffffffffu);
  uint32_t gen = (uint32_t)(h >> 32);
  pthread_mutex_lock(&net_lock);
  if (i >= 1 && i <= net_count && net_slots[i - 1]->fd >= 0 && net_slots[i - 1]->gen == gen) {
    NetSlot *s = net_slots[i - 1];
    if (s->tls) {
      st.close(s->tls);
      st.release(s->tls);
      s->tls = NULL;
    }
    close(s->fd);
    s->fd = -1;
    s->gen++;
    free(s->in);
    s->in = NULL;
    s->in_len = s->in_cap = 0;
  }
  pthread_mutex_unlock(&net_lock);
  net_status = NET_OK;
}

int32_t std_net_status(void) { return net_status; }

const char *std_net_message(void) { return net_give(net_msg, strlen(net_msg)); }
#endif  // STRATA_WASM
