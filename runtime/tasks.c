// Tasks (SPEC.md 9, 10.3 to 10.5): the part of the runtime that runs tasks and
// waits. It is compiled as the end of runtime.c, whose memory it uses.
//
// ---------------------------------------------------------------------------
// What compiled code and core.runtime call. Every function takes and gives
// words. A function borrows the values it is given; the caller holds a value
// it is given back unless the line says it is lent.
//
// Checks (9.7, 9.5)
//   int64_t strata_attention          not 0 when some task is asked to yield or to stop
//   void strata_attend(void)          what a function's entry and a loop's back edge call when it is not 0
//   word strata_task_yield(void)      lets the carrier's other ready tasks run
//
// Scopes and tasks (9.1, 9.2, 9.9)
//   word strata_scope_begin(void)     opens a scope in the running task: its handle
//   word strata_scope_end(scope)      waits until each of its tasks has ended, frees them, closes it
//   word strata_task_spawn(scope, closure, result_copy, result_release, on_panic, stack, placement, supervised)
//                                     starts a task in the scope (0: the innermost the running task has open)
//                                     that calls the closure (a block [0, routine, release, copy,
//                                     captures…], copied for it): its handle, good until the scope ends.
//                                     result_copy and result_release are its result type's routines (0: plain);
//                                     on_panic(message, trace) makes a supervised task's `Err` (0: not supervised);
//                                     stack is in bytes (0: the program's); placement is -1 anywhere, -2 here,
//                                     -3 a thread of its own, else a carrier's number
//   word strata_task_await(task)      waits for the task: its value, lent (the task's record holds it)
//   word strata_task_take(task)       waits for the task: its value, held by the caller; the record holds it no more,
//                                     and the task is never awaited again (a panic)
//   word strata_task_cancel(task)     asks a task to stop at its next cancellation point
//   word strata_task_carriers(void)   how many carriers the program has
//
// Race (9.5): a scope whose tasks are a race's arms, numbered from 0 as they are added
//   word strata_race_begin(void)
//   word strata_race_deadline(scope, at)   adds an arm that wins at the time `at`
//   word strata_race_wait(scope)      the number of the first arm to end; the others are cancelled and have stopped
//
// Channels (9.3). An end is a counted block (a sender, a receiver or a reply):
// a copy for another task is another holder, and its release closes it.
//   word strata_channel_new(capacity, reply)   a channel: its sender (a reply when `reply` is 1), held by the caller
//   word strata_channel_receiver(void)         the receiver of the channel just made, held by the caller
//   word strata_channel_send(sender, value, copy)   0 sent, 1 no receiver is left; `copy` is the value's
//                                     type's copy routine (0: plain). The value is copied; the caller keeps its own
//   word strata_channel_receive(receiver)      1 a value was taken, 0 the channel has ended
//   word strata_channel_received(void)         the value just taken, held by the caller
//   word strata_sender_close(sender)           closes this holder's copy
//   word strata_resource_drop(end)             the release routine of an end
//   word strata_resource_copy(end)             the copy routine of an end
//   word strata_resource_hold(value, close)    the running task closes `value` by `close(value)` when it ends, unless let go of first: 1, or 0 when it holds it already
//   word strata_resource_let_go(value)         the running task no longer closes `value` when it ends: 1, or 0 when it did not hold it
//
// Select (9.4): between `begin` and `wait` a send or a receive of the running
// task is not carried out: it adds an arm, numbered from 0
//   word strata_select_begin(void)
//   word strata_select_arm(number)    says the arm `number` was just added: a panic when it was not
//   word strata_select_deadline(at)   adds an arm that is ready at the time `at`
//   word strata_select_wait(void)     waits until an arm is ready and carries out that one's operation: its number
//   word strata_select_outcome(void)  for that arm: 0 a value was taken or sent, 1 the channel had ended
//                                     or no receiver was left
//
// Time (9.7)
//   word strata_time_now(void)        the run's clock, in nanoseconds
//   word strata_time_sleep(until)     waits until that time
//   word strata_time_virtual(void)    makes the run's clock virtual: it moves only when every task waits
//
// Values across tasks (9.6, 10.5): a type's copy routine is generated; it calls
//   word strata_copy_start(value)     a copy of the block with the same words, for the routine to copy the
//                                     counted words of; 0 when there is nothing to do (no block, a block never
//                                     counted, a block already copied), and then
//   word strata_copy_found(void)      is the word to use
//   word strata_copy_leaf(value)      the whole copy of a block that holds no other value
//   word strata_copy_closure(value)   the whole copy of a closure, by its own copy routine
//   word strata_share(value, copy, release)   for a capture whose type holds no channel's end and no function:
//                                     inside a `spawn` its blocks are shared by the scope, not copied (10.5);
//                                     anywhere else it is `copy(value)`
//   word strata_move_leaf(value)      for the value of an `Owned` (10.7, to try): the block itself, moved to the
//                                     message with no copy, when it has memory of its own and one holder; else a copy
//
// Arenas (10.3) and frozen values (10.4)
//   word strata_arena_begin(size)     what the running task makes from here goes to a heap of its own, of `size` bytes at most (0: no size)
//   word strata_arena_copy(arena, value, copy)   the value copied to the heap around the arena, held by the caller
//   word strata_arena_end(arena)      frees the arena's heap in one step: its blocks were never counted
//   word strata_frozen_copy(region, value, copy)   the value copied out of a frozen region, held by the caller
//   word strata_freeze(value, copy)   copies the value once into a frozen region: the region
//   word strata_frozen_value(region)  the frozen value: never counted, read by any task
//   word strata_frozen_end(region, input)  frees the region, or gives a value frozen in place its counts back;
//                                     the input, which the routine held until here, is let go of after it
//
// Waiting outside (9.11, 9.13)
//   word strata_blocking_call(function, arguments, count)   calls an `extern c blocking fn` with the `count`
//                                     words at `arguments` on a helper thread while the task is parked: its result
//   word strata_descriptor_wait(descriptor, writing, until)   waits until the descriptor can be read (or
//                                     written), or the time `until` (-1: no time): 1 ready, 0 the time passed
//
// What holds, and where it is kept:
//   - A task runs on one carrier for its whole life (`Task.carrier` is written once, by `strata_task_spawn`).
//   - A block is counted by the task whose heap it is in. A value reaches another task only as a `Message`:
//     blocks copied by the sender, linked to no heap until the receiver takes them (`adopt`).
//   - Every wait is `park`, every wake `unpark` or `unpark_outside`. A wake that comes before the park is
//     kept (`Task.woken`). Every wait looks again after it wakes.
//   - Locks are taken in one order: channels by address, then the run, then a carrier. No lock is held
//     while compiled code runs.
//   - A run counts its tasks that are not in a counted wait (`Run.busy`), under its lock, at a park and
//     an unpark only. At 0 the virtual clock moves, or the deadlock is reported.
//   - A task gives its heap back (`heap_end`) before it is marked done under the run's lock (`task_end`).
//   - A task's value is copied at its end, unless the value is all its heap holds (`heap_is_value`): then the
//     heap's memory is the message (`heap_handed`), with no copy, and the awaiter's heap takes it in (`handed_join`).
//     A heap whose pages are mostly free is compacted instead: the value is copied into fresh pages as it is
//     surveyed (`heap_compacted`), and the heap's memory goes back at the task's end.
//   - A helper thread marks its call done and unparks the task under the task's carrier's lock.
// ---------------------------------------------------------------------------

#include <errno.h>
#include <sys/mman.h>
#include <time.h>
#if defined(__APPLE__)
#include <sys/event.h>
#else
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <ucontext.h>
#endif

#if defined(__has_feature)
#if __has_feature(address_sanitizer)
#define STRATA_ASAN 1
#endif
#if __has_feature(thread_sanitizer)
#define STRATA_TSAN 1
#endif
#endif
#if defined(__SANITIZE_ADDRESS__) && !defined(STRATA_ASAN)
#define STRATA_ASAN 1
#endif
#if defined(__SANITIZE_THREAD__) && !defined(STRATA_TSAN)
#define STRATA_TSAN 1
#endif
#ifdef STRATA_ASAN
void __sanitizer_start_switch_fiber(void **fake_stack_save, const void *bottom, size_t size);
void __sanitizer_finish_switch_fiber(void *fake_stack_save, const void **bottom_old, size_t *size_old);
void __asan_unpoison_memory_region(void const volatile *address, size_t size);
#endif
#ifdef STRATA_TSAN
void *__tsan_get_current_fiber(void);
void *__tsan_create_fiber(unsigned flags);
void __tsan_destroy_fiber(void *fiber);
void __tsan_switch_to_fiber(void *fiber, unsigned flags);
#endif

// ---- switching (9.10): the registers a call must keep, saved on the stack being left ----

void strata_switch(void **from, void *to);
word strata_time_now(void);
void strata_boot(void);

#if defined(__APPLE__)
#define SYMBOL(name) "_" #name
#else
#define SYMBOL(name) #name
#endif

#if defined(__aarch64__)
__asm__(
    ".text\n"
    ".globl " SYMBOL(strata_switch) "\n"
    ".p2align 2\n"
    SYMBOL(strata_switch) ":\n"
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
    ".globl " SYMBOL(strata_boot) "\n"
    ".p2align 2\n"
    SYMBOL(strata_boot) ":\n"
    "  mov x0, x19\n"
    "  blr x20\n"
    "  brk #1\n");
#define SAVED_WORDS 20
#define SAVED_FRAME 10
#define SAVED_RETURN 11
static void *new_context(char *top, void (*entry)(void *), void *argument) {
  word *saved = (word *)top - SAVED_WORDS;
  memset(saved, 0, SAVED_WORDS * 8);
  saved[0] = (word)argument;
  saved[1] = (word)entry;
  saved[SAVED_RETURN] = (word)strata_boot;
  return saved;
}
#elif defined(__x86_64__)
// MXCSR and the x87 control word are the callee's to keep too (System V).
__asm__(
    ".text\n"
    ".globl " SYMBOL(strata_switch) "\n"
    SYMBOL(strata_switch) ":\n"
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
    ".globl " SYMBOL(strata_boot) "\n"
    SYMBOL(strata_boot) ":\n"
    "  movq %r12, %rdi\n"
    "  callq *%r13\n"
    "  ud2\n");
#define SAVED_WORDS 8
#define SAVED_FRAME 6
#define SAVED_RETURN 7
static void *new_context(char *top, void (*entry)(void *), void *argument) {
  // after the `ret` into strata_boot the stack is 16-aligned, as before a call
  word *saved = (word *)top - SAVED_WORDS - 2;
  memset(saved, 0, (SAVED_WORDS + 2) * 8);
  saved[0] = 0x037F00001F80;  // the control words a thread starts with
  saved[3] = (word)entry;     // r13
  saved[4] = (word)argument;  // r12
  saved[SAVED_RETURN] = (word)strata_boot;
  return saved;
}
#else
#error "tasks.c has no switch routine for this processor"
#endif

// ---- what there is ----

// core.memory's `Mutex`: the depth word it gives `strata_arena_copy` for a copy made straight into a heap; core.pages'
// heap word holding the `Mutex`'s cell; the cell's words of its state and its waking sender; the state's poisoned mark.
#define MUTEX_COPY (-1)
// core.memory's `ARC_SEAL`: the depth word that has `strata_arena_copy` seal a value for `arc` in place.
#define ARC_SEAL (-2)
#define HEAP_MUTEX_CELL 62
#define MUTEX_STATE 1
#define MUTEX_SENDER 7
#define MUTEX_POISONED ((word)1 << 62)

typedef struct Task Task;
typedef struct Carrier Carrier;
typedef struct Channel Channel;
typedef struct Scope Scope;

// A value on its way to another task: its word, the blocks copied for it,
// which no heap has yet, and the channel ends among them.
typedef struct Message {
  word root;
  word pages;  // the heap of core.pages its copied blocks are in, which no task has yet: 0 when none was copied
  Links *first_end, *last_end;
  size_t blocks, words;
  size_t moved;  // the words among them that came with no copy
  struct Handed *handed;  // a task's heap given with its value (`heap_handed`): its memory, no copy
} Message;

enum { SENDER = 1, RECEIVER = 2, REPLY = 3, RESOURCE = 4 };

// A channel's end as a block of its task's heap: 6 words. A RESOURCE entry is a value its task closes when it ends: `channel` is the value, `close` its close routine.
typedef struct {
  word kind;
  Channel *channel;
  word open;
  Links links;
  word close;
} End;

// A task waiting in a channel's queue, for one arm of its wait.
typedef struct Waiter {
  struct Waiter *before, *after;
  Task *task;
  int arm;
  int queued;
  int done;  // 1: the value was given or taken; 2: the channel ended, or no receiver is left
  Message message;
} Waiter;

typedef struct {
  Waiter *first, *last;
} Queue;

struct Channel {
  pthread_mutex_t lock;
  int64_t holders;  // the ends there are, open or not, under `lock`
  int64_t senders, receivers;
  int64_t capacity, count, head;
  Message *buffer;
  Queue receiving, sending;
};

enum { ARM_RECEIVE = 1, ARM_SEND = 2 };

typedef struct {
  int kind;
  Channel *channel;
  Waiter waiter;
} Arm;

enum { RUNNING, READY, PARKING, PARKED, YIELDING, ENDED };
enum { ENDED_WELL = 1, PANICKED = 2, CANCELLED = 3 };
enum { COUNTED = 1, OUTSIDE = 2 };

// A frozen region (10.4) open in a task.
typedef struct Region {
  Message message;
  word *thawed;  // for a value frozen in place: pairs of a block and the count it is given back at the region's end
  size_t thawed_count;
  word *held;  // the frozen blocks words of values leaving the region hold: each one thawed at the end is held once more for each time it is listed
  size_t held_count, held_room;
  struct Region *outer;
} Region;

struct Task {
  void *saved;  // its stack pointer while it does not run
  char *stack;  // the mapping: a guard page, then the stack; NULL for the program's first task
  size_t stack_size;
  Heap *heap;      // its own heap
  Heap *heap_now;  // where it allocates: its heap, or its innermost arena's
  Outside *outside;
  Carrier *carrier;
  Scope *scope;       // the scope it was spawned in
  Task *scope_after;  // the next task of that scope
  Scope *scopes;      // the scopes it has open, the innermost first
  Region *regions;
  Task *supervisor;  // the supervised task it is, or is below
  Task *ready_after;
  Task *all_before, *all_after;
  Task *await_after;
  Task *awaiters;
  int64_t id;
  int state;  // under its carrier's lock
  int woken;  // an unpark came while it ran: its next park returns at once
  int counted;  // it is in a counted wait (under the run's lock)
  int cancel;
  int stopping;
  int done, outcome;  // under the run's lock
  int supervised, own_thread, arm;
  int refs;
  int64_t deadline;
  int timer_at;
  int timer_wanted;  // its park waits on a real timer: set by the task under its carrier's lock
  int timed_out;
  int in_virtual;
  const char *waits_on;
  Channel *waits_channel;
  int claim;  // 0 while it waits; the arm a peer carried out, plus 1; -1 when it left unclaimed
  Message captures, result;
  word value;
  int taken;
  int given;  // its value went to a `strata_task_take`
  word result_copy, result_release, on_panic;
  char *panic_text, *panic_trace;
  Links ends;
  Arm *arms;
  int arm_count, arm_room, selecting;
  int64_t select_deadline;
  int select_deadline_arm, select_outcome;
  word received, made_receiver;
  int64_t slice;
  void *spawn_site;
  int ready_descriptor;
#ifdef STRATA_TSAN
  void *fiber;
#endif
};

struct Scope {
  Task *owner;
  Scope *outer;
  Task *tasks;
  int64_t live;
  Task *waiter;
  Heap *heap;  // the heap its task allocated in when it began: where its tasks' values go
  int race, arms, winner, deadline_arm;
  int64_t deadline;
  // the count word of the blocks it shares with its tasks (10.5), its own (0 until it shares one); those blocks, each with
  // the count it had; and the holders its task took or let go of since, by block: only the scope's own task reads or changes these
  word share_mark;
  struct SharedBlock *shared, *changes;
  size_t shared_room, shared_count, changes_room, changes_count;
  // the values a `spawn` gave to be shared: the scope holds each once more while it is open
  struct SharedRoot *roots;
  size_t root_room, root_count;
};

typedef struct SharedBlock {
  word block, count;
} SharedBlock;

typedef struct SharedRoot {
  word value, release;
} SharedRoot;

#define KEPT_STACKS 256

typedef struct Call {
  void (*work)(void *);
  void *argument;
  Task *task;
  int done;
  struct Call *after;
  struct Call *after_on_carrier;
} Call;

struct Carrier {
  pthread_mutex_t lock;
  pthread_t thread;
  int index, started, own;
  Task *ready_first, *ready_last, *run_next;
  int64_t ready_count;
  Task *current, *leaving;
  void *saved;  // the context that picks the next task
  char *scheduler_stack;
  char *signal_stack;  // where a fault's handler runs (the guard page of a task's stack, 9.10)
  Task **timers;
  int timer_count, timer_room;
  int64_t next_timer;
  int poller, wake_descriptor, watching;
  int sleeping;
  int64_t living;
  int flagged;
  int64_t switches, seen_switches, stall_steps, next_streak;
  char *stacks[KEPT_STACKS];
  int stack_count;
  // under a seed: its tasks' helper calls in the order they were made; the first is let back in when the carrier would sleep
  struct Call *calls_first, *calls_last;
#ifdef STRATA_TSAN
  void *fiber;
#endif
#ifdef STRATA_ASAN
  const void *asan_bottom;
  size_t asan_size;
#endif
};

// The program as it runs: its tasks, and its clock when that is virtual.
static struct {
  pthread_mutex_t lock;
  int64_t busy;   // the tasks that are not in a counted wait
  int64_t tasks;  // the tasks that have not ended
  int64_t ids;
  Task *all;
  int virtual_clock;
  int64_t virtual_now;
  Task **virtual_timers;
  int virtual_count, virtual_room;
} run = {.lock = PTHREAD_MUTEX_INITIALIZER};

int64_t strata_attention;
static Task main_task;
static Carrier *carriers;
static int carrier_count;
static size_t page_size, task_stack_size;
static int seeded;
static uint64_t seed_state, seed_given;
static int ticker_started;
static uint64_t schedule_hash = 1469598103934665603ull;  // under a seed: the order tasks ran in

static void report_schedule(void) { fprintf(stderr, "schedule: %016llx\n", (unsigned long long)schedule_hash); }
static int copies_on, stalls_on;
static __thread Carrier *this_carrier;

#define SEEDED_SLICE 16
#define TICK_NANOSECONDS 10000000
#define HELPERS 8

static inline Task *me_now(void) { return now()->task; }

static uint64_t random_next(void) {
  seed_state ^= seed_state << 13;
  seed_state ^= seed_state >> 7;
  seed_state ^= seed_state << 17;
  return seed_state;
}

static int64_t real_now(void) {
  struct timespec at;
  clock_gettime(CLOCK_MONOTONIC, &at);
  return (int64_t)at.tv_sec * 1000000000 + at.tv_nsec;
}

static void attention_add(int64_t change) { __atomic_add_fetch(&strata_attention, change, __ATOMIC_RELAXED); }

// ---- leaving the program ----

static void leave_program(int code) {
  fflush(stdout);
  exit(code);
}

// ---- the poller (9.8, 9.14): kqueue, or epoll woken through an eventfd ----

static void poller_start(Carrier *c) {
#if defined(__APPLE__)
  c->poller = kqueue();
  struct kevent wake;
  EV_SET(&wake, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
  kevent(c->poller, &wake, 1, NULL, 0, NULL);
#else
  c->poller = epoll_create1(EPOLL_CLOEXEC);
  c->wake_descriptor = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
  struct epoll_event wake = {.events = EPOLLIN, .data.ptr = NULL};
  epoll_ctl(c->poller, EPOLL_CTL_ADD, c->wake_descriptor, &wake);
#endif
}

static void poller_wake(Carrier *c) {
#if defined(__APPLE__)
  struct kevent wake;
  EV_SET(&wake, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
  kevent(c->poller, &wake, 1, NULL, 0, NULL);
#else
  uint64_t one = 1;
  if (write(c->wake_descriptor, &one, sizeof one) < 0) {}
#endif
}

static void poller_watch(Carrier *c, int descriptor, int writing, Task *task) {
#if defined(__APPLE__)
  struct kevent change;
  EV_SET(&change, descriptor, writing ? EVFILT_WRITE : EVFILT_READ, EV_ADD | EV_ONESHOT, 0, 0, task);
  kevent(c->poller, &change, 1, NULL, 0, NULL);
#else
  struct epoll_event change = {.events = (writing ? EPOLLOUT : EPOLLIN) | EPOLLONESHOT, .data.ptr = task};
  if (epoll_ctl(c->poller, EPOLL_CTL_ADD, descriptor, &change) < 0) epoll_ctl(c->poller, EPOLL_CTL_MOD, descriptor, &change);
#endif
}

static void poller_forget(Carrier *c, int descriptor, int writing) {
#if defined(__APPLE__)
  struct kevent change;
  EV_SET(&change, descriptor, writing ? EVFILT_WRITE : EVFILT_READ, EV_DELETE, 0, 0, NULL);
  kevent(c->poller, &change, 1, NULL, 0, NULL);
#else
  (void)writing;
  epoll_ctl(c->poller, EPOLL_CTL_DEL, descriptor, NULL);
#endif
}

static void unpark_outside(Task *task);

// Waits for a descriptor to be ready or a wake, for at most `nanoseconds` (-1: until one comes), and unparks the tasks whose descriptors are ready.
static void poller_wait(Carrier *c, int64_t nanoseconds) {
#if defined(__APPLE__)
  struct kevent events[64];
  struct timespec limit = {.tv_sec = nanoseconds / 1000000000, .tv_nsec = nanoseconds % 1000000000};
  int count = kevent(c->poller, NULL, 0, events, 64, nanoseconds < 0 ? NULL : &limit);
  for (int at = 0; at < count; at++) {
    if (events[at].filter == EVFILT_USER) continue;
    Task *task = events[at].udata;
    task->ready_descriptor = 1;
    unpark_outside(task);
  }
#else
  struct epoll_event events[64];
  int count = epoll_wait(c->poller, events, 64, nanoseconds < 0 ? -1 : (int)((nanoseconds + 999999) / 1000000));
  for (int at = 0; at < count; at++) {
    Task *task = events[at].data.ptr;
    if (!task) {
      uint64_t drained;
      if (read(c->wake_descriptor, &drained, sizeof drained) < 0) {}
      continue;
    }
    task->ready_descriptor = 1;
    unpark_outside(task);
  }
#endif
}

// ---- stacks (9.10) ----

// The size of a task's stack (9.10): `task_stack` under `[run]` in the program's strata.toml, which the build gives
// the runtime as STRATA_TASK_STACK when it compiles it (0: not given), else 8 MiB; the variable STRATA_TASK_STACK
// overrides both, in bytes or as "8 MiB".
#ifndef STRATA_TASK_STACK
#define STRATA_TASK_STACK 0
#endif
static const int64_t strata_task_stack = STRATA_TASK_STACK;

static size_t stack_size_given(void) {
  const char *text = getenv("STRATA_TASK_STACK");
  size_t size = strata_task_stack >= 16384 ? (size_t)strata_task_stack : 8u << 20;
  if (text && *text) {
    char *end;
    double count = strtod(text, &end);
    while (*end == ' ') end++;
    double unit = *end == 'K' || *end == 'k' ? 1024.0 : *end == 'M' || *end == 'm' ? 1048576.0 : *end == 'G' || *end == 'g' ? 1073741824.0 : 1.0;
    if (count * unit >= 16384.0) size = (size_t)(count * unit);
  }
  return (size + page_size - 1) / page_size * page_size;
}

// A mapping of a guard page and `size` bytes above it.
static char *stack_new(Carrier *c, size_t size) {
  if (size == task_stack_size && c && c->stack_count > 0) {
    char *kept = c->stacks[--c->stack_count];
#ifdef STRATA_ASAN
    // the frames of the task that ended on it never returned: their marks go
    __asan_unpoison_memory_region(kept + page_size, size);
#endif
    return kept;
  }
  int flags = MAP_PRIVATE | MAP_ANON;
#ifdef MAP_NORESERVE
  flags |= MAP_NORESERVE;
#endif
  char *stack = mmap(NULL, size + page_size, PROT_READ | PROT_WRITE, flags, -1, 0);
  if (stack == MAP_FAILED) fail("no memory for a task's stack");
  mprotect(stack, page_size, PROT_NONE);
  return stack;
}

static void stack_free(Carrier *c, char *stack, size_t size) {
  if (size == task_stack_size && !c->own && c->stack_count < KEPT_STACKS) {
    c->stacks[c->stack_count++] = stack;
    return;
  }
  munmap(stack, size + page_size);
}

// ---- carriers (9.8) ----

static void ready_push(Carrier *c, Task *task) {
  task->ready_after = NULL;
  if (c->ready_last) c->ready_last->ready_after = task;
  else c->ready_first = task;
  c->ready_last = task;
  c->ready_count++;
}

// The next task to run, or NULL: the one in the run-next slot, then the first of the ready list. Under a seed, one of the ready list by the seed.
static Task *ready_take(Carrier *c) {
  pthread_mutex_lock(&c->lock);
  Task *task = c->run_next;
  if (task) {
    c->run_next = NULL;
    c->next_streak++;
  } else if (c->ready_first) {
    Task *before = NULL;
    task = c->ready_first;
    if (seeded) {
      for (uint64_t skip = random_next() % (uint64_t)c->ready_count; skip > 0; skip--) {
        before = task;
        task = task->ready_after;
      }
    }
    if (before) before->ready_after = task->ready_after;
    else c->ready_first = task->ready_after;
    if (c->ready_last == task) c->ready_last = before;
    c->ready_count--;
    c->next_streak = 0;
  }
  if (task) task->state = RUNNING;
  pthread_mutex_unlock(&c->lock);
  return task;
}

// The timers of a carrier: a heap of its parked tasks by deadline, touched by its own thread only.
static void timer_swap(Carrier *c, int left, int right) {
  Task *moved = c->timers[left];
  c->timers[left] = c->timers[right];
  c->timers[right] = moved;
  c->timers[left]->timer_at = left;
  c->timers[right]->timer_at = right;
}

static void timer_settle(Carrier *c, int at) {
  while (at > 0 && c->timers[(at - 1) / 2]->deadline > c->timers[at]->deadline) {
    timer_swap(c, at, (at - 1) / 2);
    at = (at - 1) / 2;
  }
  for (;;) {
    int least = at, left = at * 2 + 1, right = at * 2 + 2;
    if (left < c->timer_count && c->timers[left]->deadline < c->timers[least]->deadline) least = left;
    if (right < c->timer_count && c->timers[right]->deadline < c->timers[least]->deadline) least = right;
    if (least == at) break;
    timer_swap(c, at, least);
    at = least;
  }
  __atomic_store_n(&c->next_timer, c->timer_count > 0 ? c->timers[0]->deadline : INT64_MAX, __ATOMIC_RELAXED);
}

static void timer_add(Carrier *c, Task *task) {
  if (c->timer_count == c->timer_room) {
    c->timer_room = c->timer_room ? c->timer_room * 2 : 16;
    c->timers = realloc(c->timers, (size_t)c->timer_room * sizeof *c->timers);
  }
  task->timer_at = c->timer_count;
  c->timers[c->timer_count++] = task;
  timer_settle(c, task->timer_at);
}

static void timer_remove(Carrier *c, Task *task) {
  int at = task->timer_at;
  if (at < 0) return;
  task->timer_at = -1;
  c->timer_count--;
  if (at < c->timer_count) {
    c->timers[at] = c->timers[c->timer_count];
    c->timers[at]->timer_at = at;
  }
  timer_settle(c, at < c->timer_count ? at : 0);
}

static void timers_fire(Carrier *c) {
  if (c->timer_count == 0) return;
  int64_t at = real_now();
  while (c->timer_count > 0 && c->timers[0]->deadline <= at) {
    Task *task = c->timers[0];
    timer_remove(c, task);
    task->timed_out = 1;
    unpark_outside(task);
  }
}

// What the context that picks tasks does with the task that just left it.
static void settle(Carrier *c, Task *task) {
  pthread_mutex_lock(&c->lock);
  if (task->state == PARKING) {
    if (task->woken) {
      task->woken = 0;
      task->state = READY;
      ready_push(c, task);
    } else {
      task->state = PARKED;
      if (task->timer_wanted) timer_add(c, task);
    }
    pthread_mutex_unlock(&c->lock);
  } else if (task->state == YIELDING) {
    task->state = READY;
    ready_push(c, task);
    pthread_mutex_unlock(&c->lock);
  } else {
    pthread_mutex_unlock(&c->lock);
    stack_free(c, task->stack, task->stack_size);
#ifdef STRATA_TSAN
    __tsan_destroy_fiber(task->fiber);
#endif
    if (__atomic_sub_fetch(&task->refs, 1, __ATOMIC_ACQ_REL) == 0) free(task);
  }
}

// Sleeps until a task of this carrier is ready, a descriptor is, or a timer is due.
static void carrier_idle(Carrier *c) {
  int64_t wait = -1;
  if (c->timer_count > 0) {
    wait = c->timers[0]->deadline - real_now();
    if (wait < 0) wait = 0;
  }
  pthread_mutex_lock(&c->lock);
  if (c->ready_first || c->run_next) {
    pthread_mutex_unlock(&c->lock);
    return;
  }
  // under a seed a helper call ends where nothing else can run, and in the order the calls were made, so the seed alone decides the order
  struct Call *first = c->calls_first;
  if (first && __atomic_load_n(&first->done, __ATOMIC_ACQUIRE) && first->task->state == PARKED) {
    c->calls_first = first->after_on_carrier;
    if (!c->calls_first) c->calls_last = NULL;
    first->task->state = READY;
    ready_push(c, first->task);
    pthread_mutex_unlock(&c->lock);
    return;
  }
  c->sleeping = 1;
  pthread_mutex_unlock(&c->lock);
  poller_wait(c, wait);
  pthread_mutex_lock(&c->lock);
  c->sleeping = 0;
  pthread_mutex_unlock(&c->lock);
}

// A carrier's own context: it runs its ready tasks one after another.
static void carrier_loop(void *given) {
  Carrier *c = given;
#ifdef STRATA_ASAN
  if (c->leaving) __sanitizer_finish_switch_fiber(NULL, &c->asan_bottom, &c->asan_size);
#endif
  for (;;) {
    if (c->leaving) {
      Task *left = c->leaving;
      int ended = left->state == ENDED;
      c->leaving = NULL;
      settle(c, left);
      if (ended && c->own) return;
    }
    timers_fire(c);
    if (c->watching > 0 && (c->switches & 63) == 0) poller_wait(c, 0);
    Task *task = ready_take(c);
    if (!task) {
      carrier_idle(c);
      continue;
    }
    timer_remove(c, task);
    Now *n = now();
    n->task = task;
    n->heap = task->heap_now;
    strata_heap_set(n->heap->pages);
    n->outside = task->outside;
    __atomic_store_n(&c->current, task, __ATOMIC_RELAXED);
    __atomic_add_fetch(&c->switches, 1, __ATOMIC_RELAXED);
    if (seeded && !c->own) schedule_hash = (schedule_hash ^ (uint64_t)task->id) * 1099511628211ull;
#ifdef STRATA_TSAN
    __tsan_switch_to_fiber(task->fiber, 0);
#endif
#ifdef STRATA_ASAN
    void *fake = NULL;
    if (task->stack) __sanitizer_start_switch_fiber(&fake, task->stack + page_size, task->stack_size);
    else __sanitizer_start_switch_fiber(&fake, c->asan_bottom, c->asan_size);
#endif
    strata_switch(&c->saved, task->saved);
#ifdef STRATA_ASAN
    __sanitizer_finish_switch_fiber(fake, NULL, NULL);
#endif
    __atomic_store_n(&c->current, NULL, __ATOMIC_RELAXED);
  }
}

static void carrier_thread_start(Carrier *c) {
  this_carrier = c;
  c->signal_stack = malloc(1 << 16);
  stack_t alternate = {.ss_sp = c->signal_stack, .ss_size = 1 << 16, .ss_flags = 0};
  sigaltstack(&alternate, NULL);
#ifdef STRATA_TSAN
  c->fiber = __tsan_get_current_fiber();
#endif
}

static void *carrier_thread(void *given) {
  Carrier *c = given;
  carrier_thread_start(c);
  carrier_loop(c);
  // a thread of one task: that task has ended
  stack_t none = {.ss_flags = SS_DISABLE};
  sigaltstack(&none, NULL);
  free(c->signal_stack);
  close(c->poller);
#if !defined(__APPLE__)
  close(c->wake_descriptor);
#endif
  free(c->timers);
  pthread_mutex_destroy(&c->lock);
  free(c);
  return NULL;
}

static void carrier_prepare(Carrier *c, int index) {
  pthread_mutex_init(&c->lock, NULL);
  c->index = index;
  c->next_timer = INT64_MAX;
  poller_start(c);
}

// The first carrier is the program's own thread: its first task runs on the thread's stack, so the context that picks tasks gets a stack of its own the first time that task leaves.
#define SCHEDULER_STACK ((size_t)1 << 18)
static void carrier_own_context(Carrier *c) {
  c->scheduler_stack = stack_new(NULL, SCHEDULER_STACK);
  c->saved = new_context(c->scheduler_stack + page_size + SCHEDULER_STACK, carrier_loop, c);
#ifdef STRATA_TSAN
  c->fiber = __tsan_create_fiber(0);
#endif
}

// Leaves the running task for its carrier's own context. It comes back when the task is run again.
static void switch_out(Task *me) {
  Carrier *c = me->carrier;
  me->heap_now = now()->heap;
  c->leaving = me;
  if (!c->saved) carrier_own_context(c);
#ifdef STRATA_TSAN
  __tsan_switch_to_fiber(c->fiber, 0);
#endif
#ifdef STRATA_ASAN
  void *fake = NULL;
  if (c->scheduler_stack) __sanitizer_start_switch_fiber(me->state == ENDED ? NULL : &fake, c->scheduler_stack + page_size, SCHEDULER_STACK);
  else __sanitizer_start_switch_fiber(me->state == ENDED ? NULL : &fake, c->asan_bottom, c->asan_size);
#endif
  strata_switch(&me->saved, c->saved);
#ifdef STRATA_ASAN
  __sanitizer_finish_switch_fiber(fake, &c->asan_bottom, &c->asan_size);
#endif
}

// ---- park and unpark (9.11) ----

static void stuck_run(void);

// Makes a task run again that waits outside a counted wait (a timer, a descriptor, a helper's call), or whose count the caller has put right: under its carrier's lock.
static void unpark_outside(Task *task) {
  Carrier *c = task->carrier;
  int wake = 0;
  pthread_mutex_lock(&c->lock);
  if (task->state == PARKED) {
    task->state = READY;
    if (!seeded && this_carrier == c && c->current && !c->run_next && c->next_streak < 64) c->run_next = task;
    else ready_push(c, task);
    wake = c->sleeping;
  } else if (task->state != ENDED) {
    task->woken = 1;
  }
  pthread_mutex_unlock(&c->lock);
  if (wake) poller_wake(c);
}

// `unpark` for a caller that holds the run's lock.
static void unpark_in_run(Task *task) {
  if (task->counted) {
    task->counted = 0;
    run.busy++;
  }
  unpark_outside(task);
}

// Makes a task run again. One that still runs keeps the wake: its next park returns at once.
static void unpark(Task *task) {
  pthread_mutex_lock(&run.lock);
  unpark_in_run(task);
  pthread_mutex_unlock(&run.lock);
}

static void virtual_remove(Task *task) {
  if (!task->in_virtual) return;
  task->in_virtual = 0;
  for (int at = 0; at < run.virtual_count; at++) {
    if (run.virtual_timers[at] == task) {
      run.virtual_timers[at] = run.virtual_timers[--run.virtual_count];
      return;
    }
  }
}

// Parks the running task until it is unparked, or until `deadline` on the
// run's clock (-1: none). It lets go of `locks` (and of the run's lock, when
// `run_held`) once the task is on its way out, and takes them back before it
// returns. `kind` says whether the wait can end on its own: a COUNTED wait (a
// channel, a task, a scope, the virtual clock) cannot. `what` and `on` are
// for the deadlock report.
static void park(Task *me, pthread_mutex_t **locks, int count, int run_held, int64_t deadline, int kind, const char *what, Channel *on) {
  Carrier *c = me->carrier;
  int on_virtual = deadline >= 0 && __atomic_load_n(&run.virtual_clock, __ATOMIC_RELAXED);
  if (!run_held) pthread_mutex_lock(&run.lock);
  pthread_mutex_lock(&c->lock);
  if (me->woken) {
    me->woken = 0;
    pthread_mutex_unlock(&c->lock);
    if (!run_held) pthread_mutex_unlock(&run.lock);
    return;
  }
  me->state = PARKING;
  me->deadline = deadline;
  me->timer_wanted = deadline >= 0 && !on_virtual;
  me->timed_out = 0;
  me->waits_on = what;
  me->waits_channel = on;
  pthread_mutex_unlock(&c->lock);
  if (on_virtual) {
    if (run.virtual_count == run.virtual_room) {
      run.virtual_room = run.virtual_room ? run.virtual_room * 2 : 16;
      run.virtual_timers = realloc(run.virtual_timers, (size_t)run.virtual_room * sizeof *run.virtual_timers);
    }
    run.virtual_timers[run.virtual_count++] = me;
    me->in_virtual = 1;
  }
  if (kind == COUNTED && (deadline < 0 || on_virtual)) {
    me->counted = 1;
    if (--run.busy == 0) stuck_run();
  }
  pthread_mutex_unlock(&run.lock);
  for (int at = count - 1; at >= 0; at--) pthread_mutex_unlock(locks[at]);
  switch_out(me);
  for (int at = 0; at < count; at++) pthread_mutex_lock(locks[at]);
  if (run_held || me->in_virtual) pthread_mutex_lock(&run.lock);
  if (me->in_virtual) {
    virtual_remove(me);
    if (!run_held) pthread_mutex_unlock(&run.lock);
  }
}

// A wait's name and the calls it was made from, for a report.
static void describe_task(Task *task) {
  fprintf(stderr, "  task %lld", (long long)task->id);
  if (task->spawn_site) {
    Dl_info info;
    if (routine_at((char *)task->spawn_site - 1, &info) && info.dli_sname) fprintf(stderr, " (spawned in %s)", shown(info.dli_sname));
  } else {
    fprintf(stderr, " (the program's first)");
  }
  fprintf(stderr, " waits on %s", task->waits_on ? task->waits_on : "nothing");
  if (task->waits_channel) {
    int64_t senders = task->waits_channel->senders;
    fprintf(stderr, " of a channel with %lld sender cop%s left", (long long)senders, senders == 1 ? "y" : "ies");
  }
}

static void describe_wait(Task *task) {
  describe_task(task);
  // a task of another carrier may still be on its way out: its frames are saved once it is parked
  Carrier *c = task->carrier;
  for (int tries = 0; tries < 2000; tries++) {
    pthread_mutex_lock(&c->lock);
    int parked = task->state == PARKED;
    pthread_mutex_unlock(&c->lock);
    if (parked) break;
    if (tries == 1999) {
      fprintf(stderr, "\n");
      return;
    }
    struct timespec pause = {.tv_sec = 0, .tv_nsec = 50000};
    nanosleep(&pause, NULL);
  }
  // the calls: the frames saved when it left, each holding the one before and where it returns to
  word *saved = task->saved;
  word *frame = (word *)saved[SAVED_FRAME];
  void *frames[32];
  int count = 0;
  frames[count++] = (void *)saved[SAVED_RETURN];
  while (frame && count < 32 && ((uintptr_t)frame & 7) == 0) {
    word *outer = (word *)frame[0];
    frames[count++] = (void *)frame[1];
    if (outer <= frame) break;
    frame = outer;
  }
  const char *names[3];
  int found = program_frames(frames, count, names, 3);
  for (int at = 0; at < found; at++) fprintf(stderr, "%s%s", at ? ", called by " : ", in ", names[at]);
  fprintf(stderr, "\n");
}

// Every task of the run waits on something that cannot end on its own (under
// the run's lock): the virtual clock moves to its next deadline, or the
// deadlock is a panic that says what each task waits on (9.7).
static void stuck_run(void) {
  if (run.virtual_count > 0) {
    Task *next = run.virtual_timers[0];
    for (int at = 1; at < run.virtual_count; at++) {
      Task *other = run.virtual_timers[at];
      if (other->deadline < next->deadline || (other->deadline == next->deadline && other->id < next->id)) next = other;
    }
    if (next->deadline > run.virtual_now) __atomic_store_n(&run.virtual_now, next->deadline, __ATOMIC_RELAXED);
    virtual_remove(next);
    next->timed_out = 1;
    unpark_in_run(next);
    return;
  }
  ended_early = 1;
  fflush(stdout);
  fprintf(stderr, "panic: a deadlock: every task waits, and no wait can end on its own\n");
  if (seeded) fprintf(stderr, "  the seed is %llu\n", (unsigned long long)seed_given);
  Task *first = run.all;
  if (first) {
    // the oldest first
    Task *last = first;
    while (last->all_after) last = last->all_after;
    for (Task *task = last; task; task = task->all_before) {
      if (task == me_now()) {
        // the task that parks last has not left yet: its frames are the ones running
        describe_task(task);
        void *frames[32];
        const char *names[3];
        int found = program_frames(frames, backtrace(frames, 32), names, 3);
        for (int at = 0; at < found; at++) fprintf(stderr, "%s%s", at ? ", called by " : ", in ", names[at]);
        fprintf(stderr, "\n");
      } else {
        describe_wait(task);
      }
    }
  }
  fflush(stderr);
  leave_program(3);
}

// ---- checks: time slices and cancellation (9.5, 9.7) ----

static void task_stop(Task *me) __attribute__((noreturn));

static int cancelled(Task *me) { return __atomic_load_n(&me->cancel, __ATOMIC_RELAXED) && !me->stopping; }

static void yield_now(Task *me) {
  Carrier *c = me->carrier;
  pthread_mutex_lock(&c->lock);
  int others = c->ready_first != NULL || c->run_next != NULL;
  if (others) me->state = YIELDING;
  pthread_mutex_unlock(&c->lock);
  if (others) switch_out(me);
}

static void stall_note(Carrier *c, int64_t steps);

// What a function's entry and a loop's back edge do when `strata_attention` is not 0: a cancelled task stops; a task whose carrier was asked yields.
void strata_attend(void) {
  Task *me = me_now();
  if (!me) return;
  // a task holding a `Mutex` (its running heap the `Mutex`'s) neither yields nor stops until it lets go
  if (strata_heap != now()->heap->pages) return;
  if (cancelled(me)) task_stop(me);
  Carrier *c = me->carrier;
  if (seeded) {
    if (--me->slice > 0) return;
    me->slice = SEEDED_SLICE;
    // no ticker runs under a seed: a task that never waits lets the due timers and the ready descriptors in here
    timers_fire(c);
    if (c->watching > 0) poller_wait(c, 0);
    yield_now(me);
    if (cancelled(me)) task_stop(me);
    return;
  }
  if (__atomic_load_n(&c->flagged, __ATOMIC_RELAXED)) {
    int64_t steps = __atomic_exchange_n(&c->stall_steps, 0, __ATOMIC_RELAXED);
    __atomic_store_n(&c->flagged, 0, __ATOMIC_RELAXED);
    attention_add(-1);
    if (steps > 0 && stalls_on) stall_note(c, steps);
    timers_fire(c);
    yield_now(me);
    if (cancelled(me)) task_stop(me);
  }
}

word strata_task_yield(void) {
  Task *me = me_now();
  if (cancelled(me)) task_stop(me);
  yield_now(me);
  return 0;
}

// The ticker (9.8): every 10 ms it flags a carrier that has run one task since its last look while another is ready there, or that has a timer due.
static void *ticker(void *given) {
  (void)given;
  for (;;) {
    struct timespec tick = {.tv_sec = 0, .tv_nsec = TICK_NANOSECONDS};
    nanosleep(&tick, NULL);
    int64_t at = real_now();
    for (int index = 0; index < carrier_count; index++) {
      Carrier *c = &carriers[index];
      if (!__atomic_load_n(&c->started, __ATOMIC_RELAXED)) continue;
      int64_t switches = __atomic_load_n(&c->switches, __ATOMIC_RELAXED);
      int running = __atomic_load_n(&c->current, __ATOMIC_RELAXED) != NULL;
      pthread_mutex_lock(&c->lock);
      int waiting = c->ready_count > 0;
      pthread_mutex_unlock(&c->lock);
      int due = __atomic_load_n(&c->next_timer, __ATOMIC_RELAXED) <= at;
      if (__atomic_load_n(&c->flagged, __ATOMIC_RELAXED)) {
        __atomic_add_fetch(&c->stall_steps, 1, __ATOMIC_RELAXED);
      } else if (running && ((waiting && switches == c->seen_switches) || due)) {
        __atomic_store_n(&c->flagged, 1, __ATOMIC_RELAXED);
        attention_add(1);
      }
      c->seen_switches = switches;
    }
  }
  return NULL;
}

// ---- stalls (9.13): a time-slice request still pending one look of the ticker later ----

typedef struct {
  char place[160], spawned[160];
  int64_t count, steps;
} Stall;
static Stall stalls[64];
static int stall_count;
static pthread_mutex_t report_lock = PTHREAD_MUTEX_INITIALIZER;

// The name of the first routine among `frames` that is the program's own.
static void place_of(void **frames, int count, char *place, size_t room) {
  const char *names[1];
  snprintf(place, room, "%s", program_frames(frames, count, names, 1) ? names[0] : "?");
}

// A stall is noted where its task asks for attention, in the routine that held the carrier, with the site that spawned the task.
static void stall_note(Carrier *c, int64_t steps) {
  void *frames[16];
  char place[160], spawned[160] = "";
  place_of(frames, backtrace(frames, 16), place, sizeof place);
  Task *task = __atomic_load_n(&c->current, __ATOMIC_RELAXED);
  Dl_info info;
  if (task && task->spawn_site && routine_at((char *)task->spawn_site - 1, &info) && info.dli_sname) snprintf(spawned, sizeof spawned, "%s", shown(info.dli_sname));
  pthread_mutex_lock(&report_lock);
  int at = 0;
  while (at < stall_count && (strcmp(stalls[at].place, place) != 0 || strcmp(stalls[at].spawned, spawned) != 0)) at++;
  if (at < 64) {
    if (at == stall_count) {
      stall_count++;
      snprintf(stalls[at].place, sizeof stalls[at].place, "%s", place);
      snprintf(stalls[at].spawned, sizeof stalls[at].spawned, "%s", spawned);
    }
    stalls[at].count++;
    stalls[at].steps += steps;
  }
  pthread_mutex_unlock(&report_lock);
}

static void report_stalls(void) {
  for (int at = 0; at < stall_count; at++) {
    fprintf(stderr, "stall: %s", stalls[at].place);
    if (stalls[at].spawned[0]) fprintf(stderr, " (a task spawned in %s)", stalls[at].spawned);
    else fprintf(stderr, " (the program's first task)");
    fprintf(stderr, " held its carrier %lld time%s past a time slice, %lld ms in all\n", (long long)stalls[at].count, stalls[at].count == 1 ? "" : "s", (long long)stalls[at].steps * (TICK_NANOSECONDS / 1000000));
  }
  if (stall_count == 0) fprintf(stderr, "stalls: none\n");
}

// ---- copies between tasks (9.6, 10.5) ----

typedef struct {
  char place[160], type[160];
  const char *what;
  int64_t count, bytes, moved;
} Copies;
static Copies copies[256];
static int copies_count;

// A copy is noted by what made it, its place, and its type: the name of the routine that copied it.
static void copy_note(const char *what, word copy, size_t bytes, size_t moved) {
  void *frames[16];
  char place[160], type[160] = "?";
  place_of(frames, backtrace(frames, 16), place, sizeof place);
  Dl_info info;
  if (routine_at((void *)copy, &info) && info.dli_sname) {
    const char *name = shown(info.dli_sname);
    size_t length = strlen(name);
    if (strncmp(name, "strata$copy<", 12) == 0 && length > 13) snprintf(type, sizeof type, "%.*s", (int)(length - 13), name + 12);
    else if (strcmp(name, "strata_copy_closure") == 0) snprintf(type, sizeof type, "a task's captures");
    else if (strcmp(name, "strata_copy_leaf") == 0) snprintf(type, sizeof type, "a block of plain words");
    else snprintf(type, sizeof type, "%s", name);
  }
  pthread_mutex_lock(&report_lock);
  int at = 0;
  while (at < copies_count && (copies[at].what != what || strcmp(copies[at].place, place) != 0 || strcmp(copies[at].type, type) != 0)) at++;
  if (at < 256) {
    if (at == copies_count) {
      copies_count++;
      copies[at].what = what;
      snprintf(copies[at].place, sizeof copies[at].place, "%s", place);
      snprintf(copies[at].type, sizeof copies[at].type, "%s", type);
    }
    copies[at].count++;
    copies[at].bytes += (int64_t)bytes;
    copies[at].moved += (int64_t)moved;
  }
  pthread_mutex_unlock(&report_lock);
}

static void report_copies(void) {
  for (int at = 0; at < copies_count; at++) {
    fprintf(stderr, "copies: %lld of %s at %s in %s, %lld bytes copied in all", (long long)copies[at].count, copies[at].type, copies[at].what, copies[at].place, (long long)copies[at].bytes);
    if (copies[at].moved > 0) fprintf(stderr, ", %lld bytes moved with no copy", (long long)copies[at].moved);
    fprintf(stderr, "\n");
  }
  if (copies_count == 0) fprintf(stderr, "copies: none\n");
}

// The blocks already copied into a frozen region, by the address of the original: a block reached twice is copied once (10.4).
typedef struct Memo {
  word *from, *to;
  size_t room, count;
} Memo;

static size_t memo_slot(Memo *memo, word from) {
  size_t at = ((uintptr_t)from >> 3) * 0x9E3779B97F4A7C15ull >> 20 & (memo->room - 1);
  while (memo->from[at] && memo->from[at] != from) at = (at + 1) & (memo->room - 1);
  return at;
}

static void memo_add(Memo *memo, word from, word to) {
  if (memo->count * 2 >= memo->room) {
    Memo old = *memo;
    memo->room = old.room ? old.room * 2 : 64;
    memo->from = calloc(memo->room, sizeof *memo->from);
    memo->to = calloc(memo->room, sizeof *memo->to);
    for (size_t at = 0; at < old.room; at++) {
      if (!old.from[at]) continue;
      size_t slot = memo_slot(memo, old.from[at]);
      memo->from[slot] = old.from[at];
      memo->to[slot] = old.to[at];
    }
    free(old.from);
    free(old.to);
  }
  size_t slot = memo_slot(memo, from);
  memo->from[slot] = from;
  memo->to[slot] = to;
  memo->count++;
}

// ---- captures shared by the scope (10.5) ----
// A value a `spawn` captures is not copied when its type holds no channel's
// end and no function: the scope shares its blocks with its tasks. A shared
// block's count word is the scope's mark, SHARED or below, its own: a task with
// no open scope of that mark counts nothing on it, so no two threads count it;
// the scope's task keeps the count it had in a list, and the holders it takes or
// lets go of since in a table. The count word is written when the block is
// marked, before any task can reach it, and when the scope ends, after its tasks
// have. Nothing changes a shared block where it is (it is not held once), and
// the scope holds each shared value once more, so none is freed while a task may
// read it. The scope's end puts the counts back.

// The count words the scopes' shared blocks were given, each scope its own.
static word share_marks_given;

// Marks a block shared by the scope, which keeps the count it had.
static void shared_add(Scope *scope, word block) {
  if (scope->shared_count == scope->shared_room) {
    scope->shared_room = scope->shared_room ? scope->shared_room * 2 : 256;
    scope->shared = realloc(scope->shared, scope->shared_room * sizeof *scope->shared);
    if (!scope->shared) out_of_memory();
  }
  scope->shared[scope->shared_count++] = (SharedBlock){block, COUNT_OF(block)};
  COUNT_OF(block) = (int32_t)scope->share_mark;
}

// The open scope of the running task that shares a block, or NULL: the task is not the one that counts it.
static Scope *sharing_scope(word block) {
  Task *me = me_now();
  word mark = COUNT_OF(block);
  for (Scope *scope = me ? me->scopes : NULL; scope; scope = scope->outer) {
    if (scope->share_mark == mark) return scope;
  }
  return NULL;
}

static size_t change_slot(Scope *scope, word block) {
  size_t at = ((uintptr_t)block >> 3) * 0x9E3779B97F4A7C15ull >> 20 & (scope->changes_room - 1);
  while (scope->changes[at].block && scope->changes[at].block != block) at = (at + 1) & (scope->changes_room - 1);
  return at;
}

// One holder more or fewer of a shared block: counted when the running task is the scope's own, nothing otherwise.
static void shared_count(word value, word change) {
  Scope *scope = sharing_scope(value);
  if (!scope) return;
  if (scope->changes_count * 2 >= scope->changes_room) {
    SharedBlock *old = scope->changes;
    size_t old_room = scope->changes_room;
    scope->changes_room = old_room ? old_room * 2 : 64;
    scope->changes = calloc(scope->changes_room, sizeof *scope->changes);
    if (!scope->changes) out_of_memory();
    for (size_t at = 0; at < old_room; at++) {
      if (old[at].block) scope->changes[change_slot(scope, old[at].block)] = old[at];
    }
    free(old);
  }
  size_t at = change_slot(scope, value);
  if (!scope->changes[at].block) {
    scope->changes[at].block = value;
    scope->changes_count++;
  }
  scope->changes[at].count += change;
}

// The copy routine `routine` of a capture's type run on the capture, whose release routine is `release`: inside a
// `spawn` the value's blocks are shared by the scope instead; anywhere else it is the copy.
word strata_share(word value, word routine, word release) {
  Now *n = now();
  // a cell captured as it is is one more holder of it, which the task lets go of
  if (!n->share_scope || n->copy_frozen || (is_block(value) && (COUNT_OF(value) == CELL || IS_ARC(COUNT_OF(value))))) return ((word (*)(word))routine)(value);
  if (n->sharing) {
    ((word (*)(word))routine)(value);
    return value;
  }
  int was_shared = !is_block(value) || IS_SHARED(COUNT_OF(value)) || COUNT_OF(value) == IMMORTAL;
  Scope *scope = n->share_scope;
  if (!scope->share_mark) scope->share_mark = SHARED - (word)__atomic_fetch_add(&share_marks_given, 1, __ATOMIC_RELAXED);
  size_t first = scope->shared_count;
  n->sharing = 1;
  ((word (*)(word))routine)(value);
  n->sharing = 0;
  if (!was_shared && scope->shared_count > first) {
    // the first block marked is the value's own
    scope->shared[first].count++;
    if (scope->root_count == scope->root_room) {
      scope->root_room = scope->root_room ? scope->root_room * 2 : 8;
      scope->roots = realloc(scope->roots, scope->root_room * sizeof *scope->roots);
    }
    scope->roots[scope->root_count++] = (SharedRoot){value, release};
  }
  return value;
}

// A scope's end: its shared blocks get their counts back, and the scope lets go of each value it held for its tasks.
static void shared_restore(Scope *scope, int let_go) {
  if (let_go) {
    for (size_t at = 0; at < scope->shared_count; at++) COUNT_OF(scope->shared[at].block) = (int32_t)scope->shared[at].count;
    for (size_t at = 0; at < scope->changes_room; at++) {
      word *block = (word *)scope->changes[at].block;
      // the scope held each value it shared, and a block it shares holds what it reaches: none was let go of by all
      if (block) COUNT_OF(block) = COUNT_OF(block) + scope->changes[at].count > 0 ? (int32_t)(COUNT_OF(block) + scope->changes[at].count) : 1;
    }
    for (size_t at = 0; at < scope->root_count; at++) drop_by(scope->roots[at].value, scope->roots[at].release);
  }
  free(scope->shared);
  free(scope->changes);
  free(scope->roots);
  scope->shared = scope->changes = NULL;
  scope->roots = NULL;
  scope->shared_room = scope->shared_count = scope->changes_room = scope->changes_count = scope->root_room = scope->root_count = 0;
  scope->share_mark = 0;
}

// Whether an address lies in the program's own file as loaded: a static block's, never one a heap made.
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/ldsyms.h>
static int in_program_image(word value) {
  // get_end gives the address before the image was slid
  word end = (word)get_end() + (word)_dyld_get_image_vmaddr_slide(0);
  return value >= (word)&_mh_execute_header && value < end;
}
#else
extern char __executable_start[], _end[];
static int in_program_image(word value) {
  return value >= (word)__executable_start && value < (word)_end;
}
#endif

// Notes a block a scope shares, which a word of a surveyed value holds: the awaiter counts that holder (`handed_join`).
static void survey_shared_note(Now *n, word value) {
  if (n->survey_shared_count == n->survey_shared_room) {
    n->survey_shared_room = n->survey_shared_room ? n->survey_shared_room * 2 : 64;
    n->survey_shared = realloc(n->survey_shared, n->survey_shared_room * sizeof *n->survey_shared);
    if (!n->survey_shared) out_of_memory();
  }
  n->survey_shared[n->survey_shared_count++] = value;
}

// A step of a survey: a block the value holds is counted once, and gone into; it must be counted by the running task, at the depth 0. A static or frozen block is left as it is, as a copy leaves it. A block a scope shares is noted for each word that holds it: the awaiter counts those holders (`handed_join`).
static word survey_step(Now *n, word value) {
  word *block = (word *)value;
  // a cell is in the cell heap, and an atomically counted block in an `arc` heap, not the task's: its holders go with the value
  if (COUNT_OF(block) == CELL || IS_ARC(COUNT_OF(block))) return 0;
  if (COUNT_OF(block) == IMMORTAL && (in_program_image(value) || DEPTH_OF(HEADER_OF(block)) == 0)) return 0;
  if (IS_SHARED(COUNT_OF(block))) {
    survey_shared_note(n, value);
    return 0;
  }
  if (COUNT_OF(block) <= 0 || DEPTH_OF(HEADER_OF(block)) != 0) {
    n->survey_failed = 1;
    return 0;
  }
  if (HEADER_OF(block) & SURVEYED) return 0;
  HEADER_OF(block) |= SURVEYED;
  if (n->survey_blocks == n->survey_reached_room) {
    n->survey_reached_room = n->survey_reached_room ? n->survey_reached_room * 2 : 1024;
    n->survey_reached = realloc(n->survey_reached, n->survey_reached_room * sizeof *n->survey_reached);
    if (!n->survey_reached) out_of_memory();
  }
  n->survey_reached[n->survey_blocks++] = value;
  n->survey_words += SIZE_OF(block) + HEADER_WORDS_OF(block);
  n->survey_last = value;
  return value;
}

// Notes that the survey went into an `Owned` (the block last gone into), whose copy routine writes over its word 1.
static void survey_owned(Now *n, word held) {
  if (n->survey_owned_count + 2 > n->survey_owned_room) {
    n->survey_owned_room = n->survey_owned_room ? n->survey_owned_room * 2 : 16;
    n->survey_owned = realloc(n->survey_owned, n->survey_owned_room * sizeof *n->survey_owned);
    if (!n->survey_owned) out_of_memory();
  }
  n->survey_owned[n->survey_owned_count++] = n->survey_last;
  n->survey_owned[n->survey_owned_count++] = held;
}

// A step of a compacting copy, which surveys as it goes (as `survey_step`): a block of the heap at the depth 0 is
// copied once, into the fresh heap of pages `compact_pages`, and gone into; a block reached again is
// held once more by its copy. A static or frozen block is left as it is; a block a scope shares is left as it is and
// noted for each word that holds it.
static word compact_step(Now *n, word value) {
  word *block = (word *)value;
  // a cell is in the cell heap, and an atomically counted block in an `arc` heap, not the task's: its holders go with the value
  if (COUNT_OF(block) == CELL || IS_ARC(COUNT_OF(block))) return 0;
  if (COUNT_OF(block) == IMMORTAL && (in_program_image(value) || DEPTH_OF(HEADER_OF(block)) == 0)) return 0;
  if (IS_SHARED(COUNT_OF(block))) {
    survey_shared_note(n, value);
    return 0;
  }
  if ((HEADER_OF(block) & SIZE_FIELD) == FORWARDED) {
    word *found = (word *)((uint64_t)block[-1] >> 16 << 3);
    COUNT_OF(found)++;
    n->copy_answer = (word)found;
    return 0;
  }
  size_t size = SIZE_OF(block);
  if (COUNT_OF(block) <= 0 || DEPTH_OF(HEADER_OF(block)) != 0) {
    n->survey_failed = 1;
    return 0;
  }
  word *copy = (word *)strata_allocate_in(n->compact_pages, (word)size);
  if (2 * n->survey_blocks + 2 > n->survey_reached_room) {
    n->survey_reached_room = n->survey_reached_room ? n->survey_reached_room * 2 : 1024;
    n->survey_reached = realloc(n->survey_reached, n->survey_reached_room * sizeof *n->survey_reached);
    if (!n->survey_reached) out_of_memory();
  }
  n->survey_reached[2 * n->survey_blocks] = value;
  n->survey_reached[2 * n->survey_blocks + 1] = block[-1];
  n->survey_blocks++;
  n->survey_words += size + HEADER_WORDS_OF(block);
  COUNT_OF(copy) = 1;
  memcpy(copy, block, size * 8);
  block[-1] = (word)((uint64_t)copy >> 3 << 16 | FORWARDED);
  return (word)copy;
}

// A step of a freezing survey: a block counted at the depth 0 is gone into once, and each reach of it tallied as a
// holder within the value; a static or frozen block is left as it is; any other block (a cell, a scope's, an arena's) fails it.
static word freeze_step(Now *n, word value) {
  word *block = (word *)value;
  if (n->freezing == 2) {
    // a value leaving a `frozen` block (`frozen_leaves_in_place`, core.memory): a frozen block of the running heap is
    // listed for each word reaching it (`strata_frozen_end` counts the ones it thaws); one of the region's own copied
    // blocks fails it; a cell is held as it is; a counted block is gone into once
    Region *region = (Region *)n->leaving;
    if (COUNT_OF(block) == CELL) return 0;
    if (COUNT_OF(block) == IMMORTAL && DEPTH_OF(HEADER_OF(block)) == 0 && !(HEADER_OF(block) & PLACED)) {
      if (!(HEADER_OF(block) & FROZEN) || in_program_image(value)) return 0;
      if (region->message.pages && strata_block_heap(value) == region->message.pages) {
        n->survey_failed = 1;
        return 0;
      }
      if (region->held_count == region->held_room) {
        region->held_room = region->held_room ? region->held_room * 2 : 1024;
        region->held = realloc(region->held, region->held_room * sizeof *region->held);
        if (!region->held) out_of_memory();
      }
      region->held[region->held_count++] = value;
      return 0;
    }
    if (COUNT_OF(block) <= 0 || DEPTH_OF(HEADER_OF(block)) != 0) {
      n->survey_failed = 1;
      return 0;
    }
    Memo *seen = n->copy_memo;
    if (seen->room && seen->from[memo_slot(seen, value)]) return 0;
    memo_add(seen, value, value);
    n->survey_last = value;
    return value;
  }
  if (COUNT_OF(block) == IMMORTAL && (in_program_image(value) || (DEPTH_OF(HEADER_OF(block)) == 0 && !(HEADER_OF(block) & PLACED)))) return 0;
  if (COUNT_OF(block) <= 0 || DEPTH_OF(HEADER_OF(block)) != 0) {
    n->survey_failed = 1;
    return 0;
  }
  Memo *memo = n->copy_memo;
  if (memo->room) {
    size_t slot = memo_slot(memo, value);
    if (memo->from[slot]) {
      n->survey_reached[3 * memo->to[slot] + 2]++;
      return 0;
    }
  }
  if (3 * n->survey_blocks + 3 > n->survey_reached_room) {
    n->survey_reached_room = n->survey_reached_room ? n->survey_reached_room * 2 : 1536;
    n->survey_reached = realloc(n->survey_reached, n->survey_reached_room * sizeof *n->survey_reached);
    if (!n->survey_reached) out_of_memory();
  }
  n->survey_reached[3 * n->survey_blocks] = value;
  n->survey_reached[3 * n->survey_blocks + 1] = COUNT_OF(block);
  n->survey_reached[3 * n->survey_blocks + 2] = 1;
  memo_add(memo, value, (word)n->survey_blocks);
  n->survey_blocks++;
  n->survey_last = value;
  return value;
}

word strata_copy_start(word value) {
  Now *n = now();
  n->copy_answer = value;
  if (!is_block(value)) return 0;
  if (n->surveying) return n->freezing ? freeze_step(n, value) : survey_step(n, value);
  if (n->compact_to) return compact_step(n, value);
  word *block = (word *)value;
  // a cell is never copied: a copy is one more holder of it, and a capture the scope shares holds none of its own
  if (COUNT_OF(block) == CELL) {
    if (!n->sharing) __atomic_add_fetch(&block[CELL_HOLDERS], 1, __ATOMIC_SEQ_CST);
    return 0;
  }
  // sealing a value for `arc` (core.memory's `arc_sealed`): each block the value holds is counted atomically where it
  // is, its holders kept, and gone into once; one counted so already is not gone into; a static one is left; a frozen
  // one is copied into the `arc` heap, as a frozen region ends while the value may live on
  if (n->arc_sealing) {
    int32_t count = COUNT_OF(block);
    if (IS_ARC(count)) return 0;
    if (count > 0) {
      COUNT_OF(block) = ARC_ZERO + count;
      ((word *)((word *)(value & ~(word)65535))[2])[HEAP_HOLDS_ARC] = 1;
      return value;
    }
    if (count != IMMORTAL || in_program_image(value) || !(HEADER_OF(block) & FROZEN)) {
      if (IS_SHARED(count)) fail("an `arc` value can't hold a value a scope shares with its tasks: build it before the scope, or in `arc` (SPEC.md 10.5)");
      if (count != IMMORTAL) freed_block_used(value);
      return 0;
    }
    Memo *seen = n->copy_memo;
    if (seen->room) {
      size_t slot = memo_slot(seen, value);
      if (seen->from[slot]) {
        COUNT_OF(seen->to[slot])++;
        n->copy_answer = seen->to[slot];
        return 0;
      }
    }
    size_t size = SIZE_OF(block);
    word *copy = (word *)strata_allocate_in(n->arc_sealing, (word)size);
    memcpy(copy, block, size * 8);
    HEADER_OF(copy) &= ~FROZEN;
    COUNT_OF(copy) = ARC_ZERO + 1;
    memo_add(seen, value, (word)copy);
    if (copies_on) copy_note("an `arc` value's frozen block", 0, size * 8, 0);
    return (word)copy;
  }
  // nor is an atomically counted block: any task holds it as it is; a frozen copy copies it, so the region holds none
  if (IS_ARC(COUNT_OF(block)) && !n->copy_frozen) {
    if (!n->sharing) __atomic_add_fetch(&COUNT_OF(block), 1, __ATOMIC_RELAXED);
    return 0;
  }
  // a block the arena placed in its outer heap, reached the first time, is already where the value goes: walked in place and counted from here (its holders within the value; a later reach is the memo's)
  if (n->copy_placed && COUNT_OF(block) == IMMORTAL && (HEADER_OF(block) & PLACED) && strata_block_heap(value) == n->copy_placed) {
    COUNT_OF(block) = 1;
    HEADER_OF(block) &= ~(PLACED | HELD_TWICE);
    if (n->copy_memo) memo_add(n->copy_memo, value, value);
    return value;
  }
  // a counted block of the heap the value goes to (an arena's input, or what it holds) is already there: held once more
  if (n->copy_outer && COUNT_OF(block) > 0 && ((word *)(value & ~(word)65535))[2] == n->copy_outer) {
    COUNT_OF(block)++;
    return 0;
  }
  // a block a scope shares with the task outlives the arena: held once more, as a dup does
  if (n->copy_outer && IS_SHARED(COUNT_OF(block))) {
    shared_count(value, 1);
    return 0;
  }
  // a never-counted block is static or frozen, and not copied, or an arena's (its depth not 0) or one an arena placed, and copied
  if (COUNT_OF(block) == IMMORTAL && (in_program_image(value) || (DEPTH_OF(HEADER_OF(block)) == 0 && !(HEADER_OF(block) & PLACED) && !(n->copy_thaw && (HEADER_OF(block) & FROZEN))))) return 0;
  if (n->sharing) {
    // a capture shared by its scope is not copied: its blocks are marked, and counted in the scope's table from here
    if (IS_SHARED(COUNT_OF(block))) return 0;
    // a block of an arena the scope began in outlives the scope's tasks: shared where it is, never changed in place again, and walked once for the counted blocks it holds
    if (COUNT_OF(block) == IMMORTAL && (DEPTH_OF(HEADER_OF(block)) != 0 || (HEADER_OF(block) & PLACED))) {
      if (DEPTH_OF(HEADER_OF(block)) > n->share_scope->heap->depth) fail("a task of a scope begun outside an arena captures a block the arena made (SPEC.md 10.3)");
      Memo *seen = n->copy_memo;
      if (seen->room && seen->from[memo_slot(seen, value)]) return 0;
      HEADER_OF(block) |= HELD_TWICE;
      memo_add(seen, value, value);
      return value;
    }
    if (COUNT_OF(block) <= 0) freed_block_used(value);
    shared_add(n->share_scope, value);
    return value;
  }
  if (COUNT_OF(block) <= 0 && !IS_SHARED(COUNT_OF(block)) && !IS_ARC(COUNT_OF(block)) && COUNT_OF(block) != IMMORTAL) freed_block_used(value);
  Memo *memo = n->copy_memo;
  if (memo && memo->room) {
    size_t slot = memo_slot(memo, value);
    if (memo->from[slot]) {
      // a block reached again is held once more by its copy
      word *found = (word *)memo->to[slot];
      if (COUNT_OF(found) > 0 || IS_ARC(COUNT_OF(found))) COUNT_OF(found)++;
      n->copy_answer = (word)found;
      return 0;
    }
  }
  Message *message = n->copy_to;
  size_t size = SIZE_OF(block);
  if (!message->pages) message->pages = strata_heap_start(strata_heap, 0);
  word *copy = (word *)strata_allocate_in(message->pages, (word)size);
  if (n->copy_frozen) HEADER_OF(copy) |= FROZEN;
  COUNT_OF(copy) = n->copy_frozen ? IMMORTAL : 1;
  memcpy(copy, block, size * 8);
  message->blocks++;
  message->words += size + HEADER_WORDS_OF(copy);
  if (memo) memo_add(memo, value, (word)copy);
  return (word)copy;
}

word strata_copy_found(void) { return now()->copy_answer; }

word strata_copy_leaf(word value) {
  word copy = strata_copy_start(value);
  return copy ? copy : now()->copy_answer;
}

// A block that holds no other value, given away by its one owner (an `Owned`, SPEC.md 10.7): the block itself, which
// is copied into the message (its page stays its heap's).
word strata_move_leaf(word value) {
  Now *n = now();
  if (n->surveying) {
    // the routine that called it writes nothing into this block from here on but its word 1: put back after the survey
    n->survey_failed = 1;
    survey_owned(n, value);
    return value;
  }
  if (n->compact_to) {
    n->survey_failed = 1;
    return value;
  }
  // a block keeps its page: it goes to the message as a copy
  return strata_copy_leaf(value);
}

// A closure is [0, routine, release routine, copy routine, what it captured…]: its copy routine copies the counted words of what it captured, in the copy.
word strata_copy_closure(word value) {
  word copy = strata_copy_start(value);
  if (!copy) return now()->copy_answer;
  word (*routine)(word) = (word (*)(word))((word *)copy)[3];
  if (routine) routine(copy);
  return copy;
}

// ---- a task's value given with its heap (SPEC.md 10.5) ----

// Whether `value` is all `heap` holds: its copy routine `copy`, run to copy nothing, reaches only blocks this heap
// counts at the depth 0 (or static, frozen and scope-shared ones), no channel's end and no `Owned`, and as many blocks and words
// as the heap has live. Then nothing but the value holds a block of the heap, and the heap may go with it.
static int heap_is_value(Heap *heap, word value, word copy) {
  if (heap->aside_count || heap->depth != 0) return 0;
  Now *n = now();
  n->surveying = 1;
  n->survey_failed = 0;
  n->survey_blocks = n->survey_words = 0;
  n->survey_owned_count = 0;
  n->survey_shared_count = 0;
  ((word (*)(word))copy)(value);
  n->surveying = 0;
  for (size_t at = 0; at < n->survey_blocks; at++) HEADER_OF(n->survey_reached[at]) &= ~SURVEYED;
  for (size_t at = 0; at < n->survey_owned_count; at += 2) ((word *)n->survey_owned[at])[1] = n->survey_owned[at + 1];
  return !n->survey_failed && n->survey_blocks == (size_t)TALLY(heap, LIVE_BLOCKS) && n->survey_words == (size_t)TALLY(heap, LIVE_WORDS);
}

// What comes with a heap given away besides its pages (which go in the message's `pages`): the scope-shared blocks the value holds, once for each holder.
typedef struct Handed {
  word *shared;
  size_t shared_count;
} Handed;

// Takes a heap's pages into a message, which its live blocks and words are counted in; the heap is left with new, empty pages.
static Handed *heap_handed(Heap *heap, Message *message) {
  Handed *handed = calloc(1, sizeof *handed);
  if (!handed) out_of_memory();
  Now *n = now();
  if (n->survey_shared_count) {
    handed->shared = malloc(n->survey_shared_count * sizeof *handed->shared);
    if (!handed->shared) out_of_memory();
    memcpy(handed->shared, n->survey_shared, n->survey_shared_count * sizeof *handed->shared);
    handed->shared_count = n->survey_shared_count;
  }
  message->blocks = (size_t)TALLY(heap, LIVE_BLOCKS);
  message->words = message->moved = (size_t)TALLY(heap, LIVE_WORDS);
  message->pages = heap->pages;
  heap->pages = strata_heap_start(heap->pages, 0);
  if (n->heap == heap) strata_heap_set(heap->pages);
  return handed;
}

// Whether the running task may take in a heap's pages into `heap`: at the depth 0, and the task counts each scope-shared block the value holds (it owns the scope sharing it).
static int handed_joinable(Heap *heap, Handed *handed) {
  if (heap->depth != 0) return 0;
  for (size_t at = 0; at < handed->shared_count; at++) {
    if (!sharing_scope(handed->shared[at])) return 0;
  }
  return 1;
}

// The scope-shared blocks a heap given with a message holds, counted by the running task that takes it in.
static void handed_join(Message *message) {
  Handed *handed = message->handed;
  for (size_t at = 0; at < handed->shared_count; at++) shared_count(handed->shared[at], 1);
  free(handed->shared);
  free(handed);
  message->handed = NULL;
}

static void handed_free(Handed *handed) {
  free(handed->shared);
  free(handed);
}

static Message message_of(word value, word copy, const char *what);

// Whether `value` is all `heap` holds, as `heap_is_value` says, found by copying it with its type's routine `copy`
// into a fresh heap of pages, with no free slot between its blocks: then the copy is the message, its pages given away
// as a heap's are, and the heap holds nothing live from here (its pages go back to the pool when it ends). Else the heap is as it was.
static int heap_compacted(Heap *heap, word value, word copy, Message *message) {
  if (heap->aside_count || heap->depth != 0) return 0;
  Now *n = now();
  Handed *handed = calloc(1, sizeof *handed);
  if (!handed) out_of_memory();
  word pages = strata_heap_start(heap->pages, 0);
  n->compact_to = handed;
  n->compact_pages = pages;
  n->survey_failed = 0;
  n->survey_blocks = n->survey_words = 0;
  n->survey_shared_count = 0;
  word root = ((word (*)(word))copy)(value);
  n->compact_to = NULL;
  n->compact_pages = 0;
  if (n->survey_failed || n->survey_blocks != (size_t)TALLY(heap, LIVE_BLOCKS) || n->survey_words != (size_t)TALLY(heap, LIVE_WORDS)) {
    for (size_t at = 0; at < n->survey_blocks; at++) {
      word *block = (word *)n->survey_reached[2 * at];
      block[-1] = n->survey_reached[2 * at + 1];
    }
    handed_free(handed);
    strata_heap_end(pages);
    return 0;
  }
  if (n->survey_shared_count) {
    handed->shared = malloc(n->survey_shared_count * sizeof *handed->shared);
    if (!handed->shared) out_of_memory();
    memcpy(handed->shared, n->survey_shared, n->survey_shared_count * sizeof *handed->shared);
    handed->shared_count = n->survey_shared_count;
  }
  *message = (Message){0};
  message->root = root;
  message->handed = handed;
  message->pages = pages;
  message->blocks = (size_t)TALLY(heap, LIVE_BLOCKS);
  message->words = (size_t)TALLY(heap, LIVE_WORDS);
  TALLY(heap, LIVE_BLOCKS) = TALLY(heap, LIVE_WORDS) = 0;
  return 1;
}

// Whether a task's heap is worth compacting before it is given away with its value: the words of its pages are
// more than eight times the live ones, and the free blocks among them would stay with the awaiter's heap.
static int heap_worth_compacting(Heap *heap) {
  return TALLY(heap, PAGE_WORDS_HELD) > 8 * (TALLY(heap, LIVE_WORDS) + TALLY(heap, LIVE_BLOCKS));
}

// The value a task ends with, as the message its awaiter takes, the task holding it no more: the task's heap itself
// when the value is all the heap holds (compacted first when the heap is mostly free blocks), else a copy.
static Message task_value_message(Task *me, word value) {
  Now *n = now();
  int movable = me->result_copy && n->heap == me->heap && !listing_leaks;
  if (movable && !poisoning && heap_worth_compacting(me->heap)) {
    Message message;
    if (heap_compacted(me->heap, value, me->result_copy, &message)) {
      if (copies_on) copy_note("the end of a task", me->result_copy, message.words * 8, 0);
      return message;
    }
  } else if (movable && heap_is_value(me->heap, value, me->result_copy)) {
    Message message = {0};
    message.root = value;
    message.handed = heap_handed(me->heap, &message);
    if (copies_on) copy_note("the end of a task", me->result_copy, 0, message.words * 8);
    return message;
  }
  // a block the value reaches twice is copied once
  Memo memo = {0};
  Memo *outer_memo = n->copy_memo;
  n->copy_memo = &memo;
  Message message = message_of(value, me->result_copy, "the end of a task");
  n->copy_memo = outer_memo;
  free(memo.from);
  free(memo.to);
  drop_by(value, me->result_release);
  return message;
}

// The value as a message: copied by its type's routine `copy`, or the word itself when its type is plain.
static Message message_of(word value, word copy, const char *what) {
  Message message = {0};
  if (!copy) {
    message.root = value;
    return message;
  }
  Now *n = now();
  Message *outer = n->copy_to;
  n->copy_to = &message;
  message.root = ((word (*)(word))copy)(value);
  n->copy_to = outer;
  if (copies_on && message.blocks > 0) copy_note(what, copy, (message.words - message.moved) * 8, message.moved * 8);
  return message;
}

static void end_close(End *end);
static void channel_let_go(Channel *channel);

// Takes a message into the running task: its blocks join the task's heap, its channel ends the task's. The value, held once.
static word adopt(Message *message) {
  Now *n = now();
  Heap *heap = n->heap;
  if (message->handed) handed_join(message);
  if (message->pages) strata_heap_adopt(heap->pages, message->pages);
  if (message->first_end) {
    Links *list = &n->task->ends;
    message->first_end->before = list->before;
    list->before->after = message->first_end;
    message->last_end->after = list;
    list->before = message->last_end;
  }
  word root = message->root;
  memset(message, 0, sizeof *message);
  return root;
}

// Lets go of a message nobody took: its channel ends close, its blocks are freed.
static void message_drop(Message *message) {
  if (message->handed) handed_free(message->handed);
  // poisoned blocks stay where they are, to be found if they are used
  if (message->pages && !poisoning) strata_heap_end(message->pages);
  for (Links *links = message->first_end; links;) {
    Links *next = links->after;
    End *end = (End *)((char *)links - offsetof(End, links));
    end_close(end);
    channel_let_go(end->channel);
    links = next;
  }
  memset(message, 0, sizeof *message);
}

// ---- channels (9.3) ----

static void queue_add(Queue *queue, Waiter *waiter) {
  waiter->after = NULL;
  waiter->before = queue->last;
  if (queue->last) queue->last->after = waiter;
  else queue->first = waiter;
  queue->last = waiter;
  waiter->queued = 1;
}

static void queue_remove(Queue *queue, Waiter *waiter) {
  if (!waiter->queued) return;
  if (waiter->before) waiter->before->after = waiter->after;
  else queue->first = waiter->after;
  if (waiter->after) waiter->after->before = waiter->before;
  else queue->last = waiter->before;
  waiter->queued = 0;
}

// The first waiter of a queue whose task still waits: that task is marked as served by this arm, and will be woken once. Waiters whose task was served elsewhere are passed by.
static Waiter *queue_claim(Queue *queue) {
  while (queue->first) {
    Waiter *waiter = queue->first;
    queue_remove(queue, waiter);
    int waiting = 0;
    if (__atomic_compare_exchange_n(&waiter->task->claim, &waiting, waiter->arm + 1, 0, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED)) return waiter;
  }
  return NULL;
}

static void buffer_push(Channel *channel, Message message) {
  channel->buffer[(channel->head + channel->count) % channel->capacity] = message;
  channel->count++;
}

static Message buffer_pop(Channel *channel) {
  Message message = channel->buffer[channel->head];
  channel->head = (channel->head + 1) % channel->capacity;
  channel->count--;
  return message;
}

static void channel_let_go(Channel *channel) {
  pthread_mutex_lock(&channel->lock);
  int64_t left = --channel->holders;
  pthread_mutex_unlock(&channel->lock);
  if (left > 0) return;
  while (channel->count > 0) {
    Message message = buffer_pop(channel);
    message_drop(&message);
  }
  pthread_mutex_destroy(&channel->lock);
  free(channel->buffer);
  free(channel);
}

// Closes an end: the channel ends for its receivers when its last sender closes, and for its senders when its last receiver goes.
static void end_close(End *end) {
  if (!end->open) return;
  end->open = 0;
  Channel *channel = end->channel;
  Message dropped[8];
  int dropping = 0;
  pthread_mutex_lock(&channel->lock);
  if (end->kind == RECEIVER) {
    if (--channel->receivers == 0) {
      for (Waiter *waiter; (waiter = queue_claim(&channel->sending));) {
        waiter->done = 2;
        unpark(waiter->task);
      }
    }
  } else if (--channel->senders == 0) {
    for (Waiter *waiter; (waiter = queue_claim(&channel->receiving));) {
      waiter->done = 2;
      unpark(waiter->task);
    }
  }
  if (channel->receivers == 0) {
    // nobody will take what is left
    while (channel->count > 0 && dropping < 8) dropped[dropping++] = buffer_pop(channel);
  }
  pthread_mutex_unlock(&channel->lock);
  for (int at = 0; at < dropping; at++) message_drop(&dropped[at]);
}

static word end_new(Channel *channel, word kind) {
  // in the task's own heap, not an arena's: the task's list of ends outlives any arena it is in
  End *end = (End *)strata_allocate_in(me_now()->heap->pages, sizeof(End) / 8);
  end->kind = kind;
  end->channel = channel;
  end->open = 1;
  Links *list = &me_now()->ends;
  end->links.after = list;
  end->links.before = list->before;
  list->before->after = &end->links;
  list->before = &end->links;
  return (word)end;
}

word strata_channel_new(word capacity, word reply) {
  Channel *channel = calloc(1, sizeof *channel);
  pthread_mutex_init(&channel->lock, NULL);
  channel->capacity = capacity;
  if (capacity > 0) channel->buffer = calloc((size_t)capacity, sizeof *channel->buffer);
  channel->holders = 2;
  channel->senders = channel->receivers = 1;
  me_now()->made_receiver = end_new(channel, RECEIVER);
  return end_new(channel, reply ? REPLY : SENDER);
}

word strata_channel_receiver(void) {
  Task *me = me_now();
  word receiver = me->made_receiver;
  me->made_receiver = 0;
  return receiver;
}

word strata_sender_close(word sender) {
  end_close((End *)sender);
  return 0;
}

// The running task's entry for a value it holds, or NULL.
static End *resource_entry(word value) {
  Links *list = &me_now()->ends;
  for (Links *links = list->after; links != list; links = links->after) {
    End *end = (End *)((char *)links - offsetof(End, links));
    if (end->kind == RESOURCE && (word)end->channel == value) return end;
  }
  return NULL;
}

word strata_resource_hold(word value, word close) {
  if (resource_entry(value)) return 0;
  // in the task's own heap, not an arena's: the task's list of ends outlives any arena it is in
  End *end = (End *)strata_allocate_in(me_now()->heap->pages, sizeof(End) / 8);
  end->kind = RESOURCE;
  end->channel = (Channel *)value;
  end->open = 1;
  end->close = close;
  Links *list = &me_now()->ends;
  end->links.after = list;
  end->links.before = list->before;
  list->before->after = &end->links;
  list->before = &end->links;
  return 1;
}

word strata_resource_let_go(word value) {
  End *end = resource_entry(value);
  if (!end) return 0;
  end->links.before->after = end->links.after;
  end->links.after->before = end->links.before;
  strata_free((word)end);
  return 1;
}

// The release routine of an end: its last holder closes it.
word strata_resource_drop(word value) {
  if (!strata_release(value)) return 0;
  End *end = (End *)value;
  end_close(end);
  end->links.before->after = end->links.after;
  end->links.after->before = end->links.before;
  channel_let_go(end->channel);
  strata_free(value);
  return 0;
}

// The copy routine of an end: the copy is another holder, which the task that takes the message gets.
word strata_resource_copy(word value) {
  if (now()->surveying || now()->compact_to) {
    // a channel's end is closed at its task's end: it never goes with a heap
    now()->survey_failed = 1;
    return value;
  }
  word copy = strata_copy_start(value);
  if (!copy) return now()->copy_answer;
  End *end = (End *)copy;
  Message *message = now()->copy_to;
  Channel *channel = end->channel;
  pthread_mutex_lock(&channel->lock);
  channel->holders++;
  if (end->open) {
    if (end->kind == RECEIVER) channel->receivers++;
    else channel->senders++;
  }
  pthread_mutex_unlock(&channel->lock);
  end->links.before = message->last_end;
  end->links.after = NULL;
  if (message->last_end) message->last_end->after = &end->links;
  else message->first_end = &end->links;
  message->last_end = &end->links;
  return copy;
}

// Whether an arm can be carried out now, under its channel's lock; when it can, it is: 1 with the value given or taken, 2 when the channel has ended or no receiver is left.
static int arm_try(Arm *arm) {
  Channel *channel = arm->channel;
  Waiter *peer;
  if (arm->kind == ARM_RECEIVE) {
    if (channel->count > 0) {
      arm->waiter.message = buffer_pop(channel);
      if ((peer = queue_claim(&channel->sending))) {
        buffer_push(channel, peer->message);
        peer->done = 1;
        unpark(peer->task);
      }
      return 1;
    }
    if ((peer = queue_claim(&channel->sending))) {
      arm->waiter.message = peer->message;
      peer->done = 1;
      unpark(peer->task);
      return 1;
    }
    return channel->senders == 0 ? 2 : 0;
  }
  if (channel->receivers == 0) return 2;
  if ((peer = queue_claim(&channel->receiving))) {
    peer->message = arm->waiter.message;
    peer->done = 1;
    unpark(peer->task);
    return 1;
  }
  if (channel->count < channel->capacity) {
    buffer_push(channel, arm->waiter.message);
    return 1;
  }
  return 0;
}

static void arms_drop(Arm *arms, int count, int except) {
  for (int at = 0; at < count; at++) {
    if (at != except && arms[at].kind == ARM_SEND) message_drop(&arms[at].waiter.message);
  }
}

// Waits until one of `arms` can be carried out, or `deadline` (-1: none), and
// carries that one out: its number, or -1 at the deadline. The channels' locks
// are taken in the order of their addresses; the task waits in each channel's
// queue at once and is served by one peer only (`Task.claim`).
static int arms_wait(Task *me, Arm *arms, int count, int64_t deadline, const char *what) {
  pthread_mutex_t *locks[count > 0 ? count : 1];
  int lock_count = 0;
  for (int at = 0; at < count; at++) {
    pthread_mutex_t *lock = &arms[at].channel->lock;
    int place = lock_count;
    int known = 0;
    for (int other = 0; other < lock_count; other++) known |= locks[other] == lock;
    if (known) continue;
    while (place > 0 && (uintptr_t)locks[place - 1] > (uintptr_t)lock) {
      locks[place] = locks[place - 1];
      place--;
    }
    locks[place] = lock;
    lock_count++;
  }
  for (int at = 0; at < lock_count; at++) pthread_mutex_lock(locks[at]);
  for (;;) {
    int first = count > 1 ? (int)((seeded ? random_next() : (uint64_t)__atomic_load_n(&me->carrier->switches, __ATOMIC_RELAXED)) % (uint64_t)count) : 0;
    for (int step = 0; step < count; step++) {
      int at = (first + step) % count;
      int done = arm_try(&arms[at]);
      if (done) {
        arms[at].waiter.done = done;
        for (int lock = lock_count - 1; lock >= 0; lock--) pthread_mutex_unlock(locks[lock]);
        arms_drop(arms, count, done == 1 ? at : -1);
        return at;
      }
    }
    int64_t at_time = deadline < 0 ? 0 : strata_time_now();
    if (deadline >= 0 && at_time >= deadline) {
      for (int lock = lock_count - 1; lock >= 0; lock--) pthread_mutex_unlock(locks[lock]);
      arms_drop(arms, count, -1);
      return -1;
    }
    __atomic_store_n(&me->claim, 0, __ATOMIC_RELEASE);
    for (int at = 0; at < count; at++) {
      arms[at].waiter.task = me;
      arms[at].waiter.arm = at;
      arms[at].waiter.done = 0;
      queue_add(arms[at].kind == ARM_RECEIVE ? &arms[at].channel->receiving : &arms[at].channel->sending, &arms[at].waiter);
    }
    park(me, locks, lock_count, 0, deadline, COUNTED, what, count > 0 ? arms[0].channel : NULL);
    int waiting = 0;
    int served = __atomic_compare_exchange_n(&me->claim, &waiting, -1, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE) ? -1 : waiting - 1;
    for (int at = 0; at < count; at++) queue_remove(arms[at].kind == ARM_RECEIVE ? &arms[at].channel->receiving : &arms[at].channel->sending, &arms[at].waiter);
    if (served >= 0) {
      for (int lock = lock_count - 1; lock >= 0; lock--) pthread_mutex_unlock(locks[lock]);
      arms_drop(arms, count, arms[served].waiter.done == 1 ? served : -1);
      return served;
    }
    if (cancelled(me)) {
      for (int lock = lock_count - 1; lock >= 0; lock--) pthread_mutex_unlock(locks[lock]);
      arms_drop(arms, count, -1);
      task_stop(me);
    }
  }
}

static Arm *arm_add(Task *me) {
  if (me->arm_count == me->arm_room) {
    me->arm_room = me->arm_room ? me->arm_room * 2 : 4;
    me->arms = realloc(me->arms, (size_t)me->arm_room * sizeof *me->arms);
  }
  Arm *arm = &me->arms[me->arm_count++];
  memset(arm, 0, sizeof *arm);
  return arm;
}

word strata_channel_send(word sender, word value, word copy) {
  Task *me = me_now();
  End *end = (End *)sender;
  if (!end->open) fail("a send on a sender that was closed");
  if (me->selecting) {
    Arm *arm = arm_add(me);
    arm->kind = ARM_SEND;
    arm->channel = end->channel;
    arm->waiter.message = message_of(value, copy, "send");
    return 0;
  }
  Arm arm = {.kind = ARM_SEND, .channel = end->channel};
  arm.waiter.message = message_of(value, copy, "send");
  arms_wait(me, &arm, 1, -1, "`send`");
  return arm.waiter.done == 1 ? 0 : 1;
}

word strata_channel_receive(word receiver) {
  Task *me = me_now();
  End *end = (End *)receiver;
  if (me->selecting) {
    Arm *arm = arm_add(me);
    arm->kind = ARM_RECEIVE;
    arm->channel = end->channel;
    return 0;
  }
  Arm arm = {.kind = ARM_RECEIVE, .channel = end->channel};
  arms_wait(me, &arm, 1, -1, "`recv`");
  if (arm.waiter.done != 1) return 0;
  me->received = adopt(&arm.waiter.message);
  return 1;
}

word strata_channel_received(void) {
  Task *me = me_now();
  word value = me->received;
  me->received = 0;
  return value;
}

// ---- select (9.4) ----

word strata_select_begin(void) {
  Task *me = me_now();
  if (me->selecting) fail("a `select` inside the operation of a `select` arm");
  me->selecting = 1;
  me->arm_count = 0;
  me->select_deadline = -1;
  me->select_deadline_arm = -1;
  return 0;
}

word strata_select_arm(word number) {
  Task *me = me_now();
  int added = me->arm_count + (me->select_deadline_arm >= 0);
  if (added != number + 1) fail("a `select` arm is one `recv`, one `send` or one clock's `after`");
  return 0;
}

word strata_select_deadline(word at) {
  Task *me = me_now();
  if (me->select_deadline_arm >= 0) fail("a `select` has one clock's `after` at most");
  me->select_deadline = at < 0 ? 0 : at;
  me->select_deadline_arm = me->arm_count;
  return 0;
}

word strata_select_wait(void) {
  Task *me = me_now();
  me->selecting = 0;
  int count = me->arm_count;
  Arm *arms = me->arms;
  int chosen = arms_wait(me, arms, count, me->select_deadline, "`select`");
  int number = me->select_deadline_arm;
  me->select_outcome = 0;
  if (chosen >= 0) {
    // the arms after the deadline's are numbered one past their place among the channel arms
    number = me->select_deadline_arm >= 0 && chosen >= me->select_deadline_arm ? chosen + 1 : chosen;
    me->select_outcome = arms[chosen].waiter.done == 1 ? 0 : 1;
    if (arms[chosen].kind == ARM_RECEIVE && arms[chosen].waiter.done == 1) me->received = adopt(&arms[chosen].waiter.message);
  }
  me->arm_count = 0;
  return number;
}

word strata_select_outcome(void) { return me_now()->select_outcome; }

// ---- time (9.7) ----

word strata_time_now(void) { return __atomic_load_n(&run.virtual_clock, __ATOMIC_RELAXED) ? __atomic_load_n(&run.virtual_now, __ATOMIC_RELAXED) : real_now(); }

word strata_time_virtual(void) {
  pthread_mutex_lock(&run.lock);
  __atomic_store_n(&run.virtual_clock, 1, __ATOMIC_RELAXED);
  pthread_mutex_unlock(&run.lock);
  return 0;
}

word strata_time_sleep(word until) {
  Task *me = me_now();
  for (;;) {
    if (strata_time_now() >= until) return 0;
    park(me, NULL, 0, 0, until, COUNTED, "a sleep", NULL);
    if (cancelled(me)) task_stop(me);
  }
}

// ---- tasks and scopes (9.1, 9.2, 9.9, 9.12) ----

static void carrier_start(Carrier *c) {
  if (__atomic_load_n(&c->started, __ATOMIC_ACQUIRE)) return;
  pthread_mutex_lock(&run.lock);
  if (!c->started) {
    if (!several_threads) {
      // from here each thread has its own state: this thread's is what the program had so far
      now_mine = now_one;
      several_threads = 1;
    }
    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setstacksize(&attributes, 1 << 20);
    pthread_create(&c->thread, &attributes, carrier_thread, c);
    pthread_attr_destroy(&attributes);
    __atomic_store_n(&c->started, 1, __ATOMIC_RELEASE);
  }
  pthread_mutex_unlock(&run.lock);
}

static void cancel_in_run(Task *task) {
  if (task->done || __atomic_exchange_n(&task->cancel, 1, __ATOMIC_ACQ_REL)) return;
  attention_add(1);
  unpark_in_run(task);
}

word strata_task_cancel(word task) {
  pthread_mutex_lock(&run.lock);
  cancel_in_run((Task *)task);
  pthread_mutex_unlock(&run.lock);
  return 0;
}

word strata_task_carriers(void) { return carrier_count; }

static Scope *scope_new(int race) {
  Task *me = me_now();
  Scope *scope = calloc(1, sizeof *scope);
  scope->owner = me;
  scope->heap = now()->heap;
  scope->outer = me->scopes;
  scope->race = race;
  scope->winner = -1;
  scope->deadline = -1;
  scope->deadline_arm = -1;
  me->scopes = scope;
  return scope;
}

word strata_scope_begin(void) { return (word)scope_new(0); }
word strata_race_begin(void) { return (word)scope_new(1); }

word strata_race_deadline(word given, word at) {
  Scope *scope = (Scope *)given;
  scope->deadline = at < 0 ? 0 : at;
  scope->deadline_arm = scope->arms++;
  return 0;
}

// Waits until no task of a scope is left, whatever is asked of the waiting task meanwhile (under the run's lock).
static void scope_drain(Task *me, Scope *scope) {
  while (scope->live > 0) {
    scope->waiter = me;
    park(me, NULL, 0, 1, -1, COUNTED, "the end of a scope", NULL);
  }
  scope->waiter = NULL;
}

// Frees a scope whose tasks have all ended: a value never taken is dropped, a value taken is let go of.
static void scope_free(Task *me, Scope *scope) {
  shared_restore(scope, !me->stopping);
  for (Task *task = scope->tasks; task;) {
    Task *next = task->scope_after;
    if (task->taken) drop_by(task->value, task->result_release);
    else message_drop(&task->result);
    free(task->panic_text);
    free(task->panic_trace);
    task->panic_text = task->panic_trace = NULL;
    if (__atomic_sub_fetch(&task->refs, 1, __ATOMIC_ACQ_REL) == 0) free(task);
    task = next;
  }
  me->scopes = scope->outer;
  free(scope);
}

word strata_scope_end(word given) {
  Task *me = me_now();
  Scope *scope = (Scope *)given;
  pthread_mutex_lock(&run.lock);
  while (scope->live > 0) {
    scope->waiter = me;
    park(me, NULL, 0, 1, -1, COUNTED, "the end of a scope", NULL);
    if (cancelled(me)) {
      scope->waiter = NULL;
      pthread_mutex_unlock(&run.lock);
      task_stop(me);
    }
  }
  scope->waiter = NULL;
  pthread_mutex_unlock(&run.lock);
  scope_free(me, scope);
  return 0;
}

word strata_race_wait(word given) {
  Task *me = me_now();
  Scope *scope = (Scope *)given;
  pthread_mutex_lock(&run.lock);
  while (scope->winner < 0) {
    if (scope->deadline >= 0 && strata_time_now() >= scope->deadline) {
      scope->winner = scope->deadline_arm;
      break;
    }
    scope->waiter = me;
    park(me, NULL, 0, 1, scope->deadline, COUNTED, "a `race`", NULL);
    if (scope->winner < 0 && cancelled(me)) {
      scope->waiter = NULL;
      pthread_mutex_unlock(&run.lock);
      task_stop(me);
    }
  }
  for (Task *task = scope->tasks; task; task = task->scope_after) cancel_in_run(task);
  scope_drain(me, scope);
  pthread_mutex_unlock(&run.lock);
  return scope->winner;
}

// The end of a task: its ends close and its heap is given back, and only then is it marked done under the run's lock, where another task first sees its end (9.12). It never returns.
static void task_end(Task *me, int outcome) __attribute__((noreturn));
static void task_end(Task *me, int outcome) {
  Now *n = now();
  Outside *outside = me->outside;
  if (strata_heap != n->heap->pages) {
    // it ended in a heap not its own (core.memory's `heap_switched`): the `Mutex` it holds is poisoned, and its waiters, woken by its closed sender, panic. A `Mutex`'s own heap names its cell; for one of a site's heaps (core.pages' `site_heap`), the task's own heap names it
    word *cell = (word *)((word *)strata_heap)[HEAP_MUTEX_CELL];
    if (!cell) cell = (word *)((word *)n->heap->pages)[HEAP_MUTEX_CELL];
    if (cell) {
      __atomic_add_fetch(&cell[MUTEX_STATE], MUTEX_POISONED, __ATOMIC_SEQ_CST);
      end_close((End *)cell[MUTEX_SENDER]);
    }
    strata_heap_set(n->heap->pages);
  }
  // the values held are closed first, the latest first: a close may still send, read or write; its routine lets go of its entry and the count it held
  for (;;) {
    End *latest = NULL;
    for (Links *links = me->ends.before; links != &me->ends; links = links->before) {
      End *end = (End *)((char *)links - offsetof(End, links));
      if (end->kind == RESOURCE) { latest = end; break; }
    }
    if (!latest) break;
    word value = (word)latest->channel;
    ((word (*)(word))latest->close)(value);
    strata_resource_let_go(value);
  }
  free(outside->last_error.bytes);
  free(outside->run_output.bytes);
  free(outside->run_errors.bytes);
  free(outside->answer.bytes);
  for (size_t at = 0; at < outside->run_count; at++) free(outside->run_arguments[at]);
  free(outside->run_arguments);
  free(outside->run_folder);
  for (word at = 0; at < outside->folder_count; at++) free(outside->folder_names[at]);
  free(outside->folder_names);
  for (Links *links = me->ends.after; links != &me->ends;) {
    Links *next = links->after;
    End *end = (End *)((char *)links - offsetof(End, links));
    end_close(end);
    channel_let_go(end->channel);
    links = next;
  }
  me->ends.before = me->ends.after = &me->ends;
  while (n->heap != me->heap) {
    Heap *arena = n->heap;
    n->heap = arena->outer;
    strata_heap_set(n->heap->pages);
    heap_end(arena, 0);
    free(arena);
  }
  heap_end(me->heap, outcome == ENDED_WELL);
  free(me->arms);
  me->arms = NULL;
  Scope *scope = me->scope;
  pthread_mutex_lock(&run.lock);
  me->outcome = outcome;
  me->done = 1;
  for (Task *waiting = me->awaiters; waiting; waiting = waiting->await_after) unpark_in_run(waiting);
  me->awaiters = NULL;
  scope->live--;
  if (scope->race && scope->winner < 0 && outcome != CANCELLED) scope->winner = me->arm;
  if (scope->waiter && (scope->live == 0 || scope->race)) unpark_in_run(scope->waiter);
  if (me->all_before) me->all_before->all_after = me->all_after;
  else run.all = me->all_after;
  if (me->all_after) me->all_after->all_before = me->all_before;
  run.tasks--;
  if (--run.busy == 0 && run.tasks > 0) stuck_run();
  pthread_mutex_unlock(&run.lock);
  if (__atomic_load_n(&me->cancel, __ATOMIC_RELAXED)) attention_add(-1);
  Carrier *c = me->carrier;
  __atomic_sub_fetch(&c->living, 1, __ATOMIC_RELAXED);
  pthread_mutex_lock(&c->lock);
  me->state = ENDED;
  pthread_mutex_unlock(&c->lock);
  switch_out(me);
  abort();
}

// Stops the running task where it is (9.5): the tasks it started are cancelled and waited for, what it holds goes with its heap, its ends close. A task stopped because of a panic below it ends as panicked.
static void task_stop(Task *me) {
  me->stopping = 1;
  me->selecting = 0;
  for (int at = 0; at < me->arm_count; at++) {
    if (me->arms[at].kind == ARM_SEND) message_drop(&me->arms[at].waiter.message);
  }
  me->arm_count = 0;
  while (me->scopes) {
    Scope *scope = me->scopes;
    pthread_mutex_lock(&run.lock);
    for (Task *task = scope->tasks; task; task = task->scope_after) cancel_in_run(task);
    scope_drain(me, scope);
    pthread_mutex_unlock(&run.lock);
    for (Task *task = scope->tasks; task; task = task->scope_after) task->taken = 0, task->value = 0;
    scope_free(me, scope);
  }
  while (me->regions) {
    Region *region = me->regions;
    me->regions = region->outer;
    free(region->thawed);
    message_drop(&region->message);
    free(region);
  }
  message_drop(&me->captures);
  task_end(me, me->panic_text ? PANICKED : CANCELLED);
}

// A task's own first call, on its own stack.
static void task_main(void *given) {
  Task *me = given;
#ifdef STRATA_ASAN
  __sanitizer_finish_switch_fiber(NULL, NULL, NULL);
#endif
  if (cancelled(me)) task_stop(me);
  word closure = adopt(&me->captures);
  word result = ((word (*)(word))((word *)closure)[1])(closure);
  drop_by(closure, (word)strata_drop_closure);
  me->result = task_value_message(me, result);
  task_end(me, ENDED_WELL);
}

// The carrier with the fewest tasks living on it, the spawner's own on a tie (9.9).
static Carrier *carrier_least(Carrier *own) {
  Carrier *least = own->own ? &carriers[0] : own;
  int64_t fewest = __atomic_load_n(&least->living, __ATOMIC_RELAXED);
  for (int index = 0; index < carrier_count; index++) {
    int64_t living = __atomic_load_n(&carriers[index].living, __ATOMIC_RELAXED);
    if (living < fewest) {
      least = &carriers[index];
      fewest = living;
    }
  }
  return least;
}

word strata_task_spawn(word given, word closure, word result_copy, word result_release, word on_panic, word stack, word placement, word supervised) {
  Task *me = me_now();
  if (cancelled(me)) task_stop(me);
  // a `spawn` in a lambda's body names no scope: it goes to the innermost one the running task has open
  Scope *scope = given ? (Scope *)given : me->scopes;
  if (!scope) fail("a `spawn` with no scope open in its task");
  // a scope a task may spawn into is one it has open: a lambda kept past the end of the scope it was written in names an ended one
  Scope *open = me->scopes;
  while (open && open != scope) open = open->outer;
  if (!open) fail("a `spawn` into a scope that has ended: a lambda that spawns was kept past the end of the scope it was written in (SPEC.md 9.1)");
  Task *task = calloc(1, sizeof *task + sizeof(Heap) + sizeof(Outside));
  task->heap = (Heap *)(task + 1);
  task->outside = (Outside *)(task->heap + 1);
  heap_start(task->heap, NULL);
  task->heap_now = task->heap;
  task->ends.before = task->ends.after = &task->ends;
  Now *sharer = now();
  sharer->share_scope = scope;
  Memo captured = {0};
  Memo *outer_memo = sharer->copy_memo;
  sharer->copy_memo = &captured;
  task->captures = message_of(closure, (word)strata_copy_closure, "`spawn`");
  sharer->copy_memo = outer_memo;
  free(captured.from);
  free(captured.to);
  sharer->share_scope = NULL;
  task->result_copy = result_copy;
  task->result_release = result_release;
  task->on_panic = on_panic;
  task->supervised = on_panic != 0 || supervised != 0;
  task->supervisor = task->supervised ? task : me->supervisor;
  task->scope = scope;
  task->timer_at = -1;
  task->deadline = -1;
  task->refs = 2;
  task->slice = SEEDED_SLICE;
  task->spawn_site = __builtin_return_address(0);
  task->stack_size = stack > 0 ? ((size_t)stack + page_size - 1) / page_size * page_size : task_stack_size;
  if (task->stack_size < 4 * page_size) task->stack_size = 4 * page_size;
  Carrier *c;
  if (seeded) {
    c = &carriers[0];
  } else if (placement == -3) {
    c = calloc(1, sizeof *c);
    carrier_prepare(c, -1);
    c->own = 1;
    task->own_thread = 1;
  } else if (placement == -2 && !me->carrier->own) {
    c = me->carrier;
  } else if (placement >= 0) {
    c = &carriers[placement % carrier_count];
  } else {
    c = carrier_least(me->carrier);
  }
  task->carrier = c;
  task->stack = stack_new(me->carrier, task->stack_size);
  task->saved = new_context(task->stack + page_size + task->stack_size, task_main, task);
#ifdef STRATA_TSAN
  task->fiber = __tsan_create_fiber(0);
#endif
  pthread_mutex_lock(&run.lock);
  task->id = ++run.ids;
  task->arm = scope->arms++;
  task->scope_after = scope->tasks;
  scope->tasks = task;
  scope->live++;
  task->all_after = run.all;
  if (run.all) run.all->all_before = task;
  run.all = task;
  run.busy++;
  run.tasks++;
  if (!seeded && !ticker_started) {
    ticker_started = 1;
    pthread_t thread;
    pthread_create(&thread, NULL, ticker, NULL);
    pthread_detach(thread);
  }
  pthread_mutex_unlock(&run.lock);
  __atomic_add_fetch(&c->living, 1, __ATOMIC_RELAXED);
  task->state = PARKED;
  if (!c->started) {
    if (c->own) {
      pthread_mutex_lock(&run.lock);
      if (!several_threads) {
        now_mine = now_one;
        several_threads = 1;
      }
      pthread_mutex_unlock(&run.lock);
      task->state = READY;
      ready_push(c, task);
      c->started = 1;
      pthread_create(&c->thread, NULL, carrier_thread, c);
      pthread_detach(c->thread);
      return (word)task;
    }
    carrier_start(c);
  }
  // a task woken by the running one would go next: a new task waits its turn
  pthread_mutex_lock(&c->lock);
  task->state = READY;
  ready_push(c, task);
  int wake = c->sleeping;
  pthread_mutex_unlock(&c->lock);
  if (wake) poller_wake(c);
  return (word)task;
}

word strata_task_await(word given) {
  Task *me = me_now();
  Task *task = (Task *)given;
  pthread_mutex_lock(&run.lock);
  while (!task->done) {
    me->await_after = task->awaiters;
    task->awaiters = me;
    park(me, NULL, 0, 1, -1, COUNTED, "`await`", NULL);
    // out of the queue, whoever woke it
    for (Task **link = &task->awaiters; *link; link = &(*link)->await_after) {
      if (*link == me) {
        *link = me->await_after;
        break;
      }
    }
    if (!task->done && cancelled(me)) {
      pthread_mutex_unlock(&run.lock);
      task_stop(me);
    }
  }
  pthread_mutex_unlock(&run.lock);
  if (task->given) fail("`await` of a task whose value was taken");
  if (task->taken) return task->value;
  // the task's record holds the value until its scope ends: it goes to the scope's heap, not to an arena opened since
  Now *n = now();
  Heap *running = n->heap;
  if (task->scope && task->scope->owner == me && task->scope->heap) {
    n->heap = task->scope->heap;
    strata_heap_set(n->heap->pages);
  }
  if (task->outcome == ENDED_WELL) {
    if (task->result.handed && !handed_joinable(n->heap, task->result.handed)) {
      // a heap at the depth 0 joins no arena's, and a task that does not own the scope sharing a block counts no holder of it: the value is copied out of the heap
      Message handed = task->result;
      task->result = message_of(handed.root, task->result_copy, "`await`");
      handed_free(handed.handed);
    }
    task->value = adopt(&task->result);
  } else if (task->outcome == PANICKED && task->on_panic) {
    const char *message = task->panic_text ? task->panic_text : "";
    const char *trace = task->panic_trace ? task->panic_trace : "";
    word message_text = text_of(message, strlen(message)), trace_text = text_of(trace, strlen(trace));
    task->value = ((word (*)(word, word))task->on_panic)(message_text, trace_text);
    strata_drop(message_text);
    strata_drop(trace_text);
  } else {
    n->heap = running;
    strata_heap_set(n->heap->pages);
    // a task that was stopped has no value: the task that waited for it is being stopped too
    if (cancelled(me)) task_stop(me);
    fail("`await` of a task that was cancelled");
  }
  n->heap = running;
  strata_heap_set(n->heap->pages);
  task->taken = 1;
  return task->value;
}

word strata_task_take(word given) {
  Task *task = (Task *)given;
  word value = strata_task_await(given);
  task->taken = 0;
  task->value = 0;
  task->given = 1;
  return value;
}

// ---- panics (9.2) ----

static void overflow_landing(void) { task_panic("the stack is too deep", 21); }

// A fault at `address`: when it is in the guard page of the running task's stack, the task goes on in `overflow_landing` at the top of its stack, off the signal's stack, and 1 is given.
static int task_fault(void *address, void *context) {
  Task *me = me_now();
  if (!me || !me->stack) return 0;
  char *at = address;
  if (at < me->stack || at >= me->stack + page_size) return 0;
  uintptr_t top = ((uintptr_t)me->stack + page_size + me->stack_size - 1024) & ~(uintptr_t)15;
#if defined(__APPLE__) && defined(__aarch64__)
  ucontext_t *machine = context;
  machine->uc_mcontext->__ss.__pc = (uint64_t)overflow_landing;
  machine->uc_mcontext->__ss.__sp = top;
  machine->uc_mcontext->__ss.__fp = 0;
  machine->uc_mcontext->__ss.__lr = 0;
#elif defined(__aarch64__)
  ucontext_t *machine = context;
  machine->uc_mcontext.pc = (uint64_t)overflow_landing;
  machine->uc_mcontext.sp = top;
  machine->uc_mcontext.regs[29] = 0;
  machine->uc_mcontext.regs[30] = 0;
#elif defined(__APPLE__) && defined(__x86_64__)
  ucontext_t *machine = context;
  machine->uc_mcontext->__ss.__rip = (uint64_t)overflow_landing;
  machine->uc_mcontext->__ss.__rsp = top - 8;
  machine->uc_mcontext->__ss.__rbp = 0;
#else
  ucontext_t *machine = context;
  machine->uc_mcontext.gregs[REG_RIP] = (greg_t)overflow_landing;
  machine->uc_mcontext.gregs[REG_RSP] = (greg_t)(top - 8);
  machine->uc_mcontext.gregs[REG_RBP] = 0;
#endif
  return 1;
}

// A panic of the running task. Inside a supervised task it is that task's: the task that panicked stops, and so does the supervised one above it. Anywhere else it ends the program with the message and the calls that led to it, exit code 3.
static void task_panic(const char *message, size_t length) {
  Task *me = me_now();
  Task *supervisor = me ? me->supervisor : NULL;
  if (supervisor && !me->stopping) {
    void *frames[48];
    char trace[4096];
    trace_text(trace, sizeof trace, frames, backtrace(frames, 48));
    pthread_mutex_lock(&run.lock);
    if (!supervisor->panic_text) {
      supervisor->panic_text = strndup(message, length);
      supervisor->panic_trace = strdup(trace);
    }
    if (supervisor != me) cancel_in_run(supervisor);
    pthread_mutex_unlock(&run.lock);
    task_stop(me);
  }
  ended_early = 1;
  fflush(stdout);
  fputs("panic: ", stderr);
  fwrite(message, 1, length, stderr);
  fputc('\n', stderr);
  print_trace();
  leave_program(3);
}

// ---- helper threads and blocking calls (9.13) ----


static struct {
  pthread_mutex_t lock;
  pthread_cond_t more;
  Call *first, *last;
  int threads, idle;
} helpers = {.lock = PTHREAD_MUTEX_INITIALIZER, .more = PTHREAD_COND_INITIALIZER};

static void *helper(void *given) {
  (void)given;
  pthread_mutex_lock(&helpers.lock);
  for (;;) {
    while (!helpers.first) {
      helpers.idle++;
      pthread_cond_wait(&helpers.more, &helpers.lock);
      helpers.idle--;
    }
    Call *call = helpers.first;
    helpers.first = call->after;
    if (!helpers.first) helpers.last = NULL;
    pthread_mutex_unlock(&helpers.lock);
    call->work(call->argument);
    // done and the wake under the task's carrier's lock: the task cannot end before the wake
    Task *task = call->task;
    Carrier *c = task->carrier;
    int wake = 0;
    pthread_mutex_lock(&c->lock);
    __atomic_store_n(&call->done, 1, __ATOMIC_RELEASE);
    if (seeded) {
      wake = c->sleeping;
    } else if (task->state == PARKED) {
      task->state = READY;
      ready_push(c, task);
      wake = c->sleeping;
    } else {
      task->woken = 1;
    }
    pthread_mutex_unlock(&c->lock);
    if (wake) poller_wake(c);
    pthread_mutex_lock(&helpers.lock);
  }
  return NULL;
}

// Runs `work(argument)`, which may wait in the operating system, on a helper thread while the running task is parked (law blocking_frees_carrier). A task with a thread to itself, or the program before it has started a carrier, runs it in place: nothing else waits there.
static void outside_call(void (*work)(void *), void *argument) {
  Task *me = me_now();
  // before the first carrier starts the program is one thread and one task: no carrier runs to be freed
  if (!me || me->own_thread) {
    work(argument);
    return;
  }
  if (!several_threads) {
    // the program's one task runs the call in place; with other tasks the call leaves the carrier to them (9.7), so from here each thread has its own state
    if (__atomic_load_n(&run.tasks, __ATOMIC_RELAXED) <= 1) {
      work(argument);
      return;
    }
    pthread_mutex_lock(&run.lock);
    if (!several_threads) {
      now_mine = now_one;
      several_threads = 1;
    }
    pthread_mutex_unlock(&run.lock);
  }
  Call call = {.work = work, .argument = argument, .task = me};
  if (seeded) {
    Carrier *c = me->carrier;
    pthread_mutex_lock(&c->lock);
    if (c->calls_last) c->calls_last->after_on_carrier = &call;
    else c->calls_first = &call;
    c->calls_last = &call;
    pthread_mutex_unlock(&c->lock);
  }
  pthread_mutex_lock(&helpers.lock);
  if (helpers.last) helpers.last->after = &call;
  else helpers.first = &call;
  helpers.last = &call;
  if (helpers.idle == 0 && helpers.threads < HELPERS) {
    helpers.threads++;
    pthread_t thread;
    pthread_create(&thread, NULL, helper, NULL);
    pthread_detach(thread);
  }
  pthread_cond_signal(&helpers.more);
  pthread_mutex_unlock(&helpers.lock);
  // a call cannot be cancelled midway: a cancelled task stops when it returns
  while (!__atomic_load_n(&call.done, __ATOMIC_ACQUIRE)) park(me, NULL, 0, 0, -1, OUTSIDE, "a blocking call", NULL);
  if (seeded) {
    // a task woken by something else after the call ended leaves before its carrier let it in
    Carrier *c = me->carrier;
    pthread_mutex_lock(&c->lock);
    struct Call **link = &c->calls_first, *before = NULL;
    while (*link && *link != &call) {
      before = *link;
      link = &(*link)->after_on_carrier;
    }
    if (*link) {
      *link = call.after_on_carrier;
      if (c->calls_last == &call) c->calls_last = before;
    }
    pthread_mutex_unlock(&c->lock);
  }
}

typedef struct {
  word function;
  word *arguments;
  word count, result;
  int error;
} Blocking;

// Calls the function with as many words as it takes.
static void blocking_work(void *given) {
  Blocking *call = given;
  word *a = call->arguments;
  switch (call->count) {
    case 0: call->result = ((word (*)(void))call->function)(); break;
    case 1: call->result = ((word (*)(word))call->function)(a[0]); break;
    case 2: call->result = ((word (*)(word, word))call->function)(a[0], a[1]); break;
    case 3: call->result = ((word (*)(word, word, word))call->function)(a[0], a[1], a[2]); break;
    case 4: call->result = ((word (*)(word, word, word, word))call->function)(a[0], a[1], a[2], a[3]); break;
    case 5: call->result = ((word (*)(word, word, word, word, word))call->function)(a[0], a[1], a[2], a[3], a[4]); break;
    case 6: call->result = ((word (*)(word, word, word, word, word, word))call->function)(a[0], a[1], a[2], a[3], a[4], a[5]); break;
    case 7: call->result = ((word (*)(word, word, word, word, word, word, word))call->function)(a[0], a[1], a[2], a[3], a[4], a[5], a[6]); break;
    default: call->result = ((word (*)(word, word, word, word, word, word, word, word))call->function)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]); break;
  }
  call->error = errno;
}

word strata_blocking_call(word function, word arguments, word count) {
  if (count > 8) fail("a blocking call with more than 8 arguments");
  Blocking call = {.function = function, .arguments = (word *)arguments, .count = count};
  outside_call(blocking_work, &call);
  Task *me = me_now();
  if (me && cancelled(me)) task_stop(me);
  // the call's errno, as the caller's thread would have seen it had the call run in place
  errno = call.error;
  return call.result;
}

word strata_descriptor_wait(word descriptor, word writing, word until) {
  Task *me = me_now();
  Carrier *c = me->carrier;
  me->ready_descriptor = 0;
  poller_watch(c, (int)descriptor, writing != 0, me);
  c->watching++;
  for (;;) {
    park(me, NULL, 0, 0, until, OUTSIDE, "a descriptor", NULL);
    if (me->ready_descriptor) break;
    if (cancelled(me) || (until >= 0 && real_now() >= until)) {
      poller_forget(c, (int)descriptor, writing != 0);
      break;
    }
  }
  c->watching--;
  if (!me->ready_descriptor && cancelled(me)) task_stop(me);
  return me->ready_descriptor;
}

// ---- arenas (10.3) and frozen values (10.4) ----


// `size` bytes, or 0 for an arena with no size: an allocation past it panics (10.3).
word strata_arena_begin(word size) {
  Now *n = now();
  if (n->heap->depth >= 250) fail("arenas inside each other too deep");
  Heap *arena = malloc(sizeof *arena);
  size_t words = (size_t)size / 8;
  heap_start(arena, n->heap);
  strata_heap_limit(arena->pages, (word)words);
  if (strata_staging_start) strata_staging_start(arena->pages, n->heap->pages);
  n->heap = arena;
  strata_heap_set(n->heap->pages);
  return (word)arena;
}

word strata_arena_copy(word given, word value, word copy) {
  Heap *arena = (Heap *)given;
  if (!copy) return value;
  Now *n = now();
  if (arena->depth == ARC_SEAL) {
    // the value sealed for `arc` where it is (core.memory's `arc_sealed`): the heap is the `arc` heap a frozen block is copied into
    Memo memo = {0};
    Memo *outer_memo = n->copy_memo;
    word outer_sealing = n->arc_sealing;
    n->copy_memo = &memo;
    n->arc_sealing = arena->pages;
    word root = ((word (*)(word))copy)(value);
    n->arc_sealing = outer_sealing;
    n->copy_memo = outer_memo;
    free(memo.from);
    free(memo.to);
    return root;
  }
  if (arena->depth == MUTEX_COPY) {
    // a copy into the heap `arena->pages` directly (core.memory's `Mutex`: its heap, or its locker's): its ends join the running task's
    Message message = {0};
    message.pages = arena->pages;
    Memo memo = {0};
    Memo *outer_memo = n->copy_memo;
    Message *outer = n->copy_to;
    n->copy_memo = &memo;
    n->copy_to = &message;
    word root = ((word (*)(word))copy)(value);
    n->copy_to = outer;
    n->copy_memo = outer_memo;
    free(memo.from);
    free(memo.to);
    message.pages = 0;
    message.root = root;
    return adopt(&message);
  }
  Memo memo = {0};
  Memo *outer_memo = n->copy_memo;
  n->copy_memo = &memo;
  word list = ((word *)arena->pages)[HEAP_DESTINATION];
  word placed = list > 0 ? ((word *)list)[0] : 0;
  word outer_placed = n->copy_placed;
  n->copy_placed = placed;
  word outer_heap = n->copy_outer;
  n->copy_outer = arena->outer->pages;
  Message message = message_of(value, copy, "the end of an arena");
  n->copy_outer = outer_heap;
  n->copy_placed = outer_placed;
  n->copy_memo = outer_memo;
  free(memo.from);
  free(memo.to);
  Heap *inside = n->heap;
  n->heap = arena->outer;
  strata_heap_set(n->heap->pages);
  word copied = adopt(&message);
  // the placed blocks the value did not reach are freed
  if (placed) strata_placed_freed(arena->pages);
  n->heap = inside;
  strata_heap_set(n->heap->pages);
  return copied;
}

word strata_arena_end(word given) {
  Heap *arena = (Heap *)given;
  Now *n = now();
  n->heap = arena->outer;
  strata_heap_set(n->heap->pages);
  // nothing outside points into a sealed arena: its blocks, never counted, go all at once; blocks it placed outside and never gave (no value copied out) are freed
  if (((word *)arena->pages)[HEAP_DESTINATION] > 0) strata_placed_freed(arena->pages);
  heap_end(arena, 0);
  free(arena);
  return 0;
}

// Freezes a value where it is when every holder of each block it reaches is within it (`frozen_in_place`, core.memory):
// its blocks are never counted until the region's end gives their counts back; else it is copied into the region.
static int frozen_in_place(Region *region, word value, word copy) {
  if (!is_block(value) || poisoning) return 0;
  Now *n = now();
  Memo memo = {0};
  Memo *outer_memo = n->copy_memo;
  n->copy_memo = &memo;
  n->surveying = n->freezing = 1;
  n->survey_failed = 0;
  n->survey_blocks = 0;
  n->survey_owned_count = 0;
  n->survey_shared_count = 0;
  ((word (*)(word))copy)(value);
  n->surveying = n->freezing = 0;
  n->copy_memo = outer_memo;
  free(memo.from);
  free(memo.to);
  for (size_t at = 0; at < n->survey_owned_count; at += 2) ((word *)n->survey_owned[at])[1] = n->survey_owned[at + 1];
  int held_within = !n->survey_failed && n->survey_owned_count == 0;
  for (size_t at = 0; held_within && at < n->survey_blocks; at++) held_within = n->survey_reached[3 * at + 1] == n->survey_reached[3 * at + 2];
  if (!held_within) return 0;
  region->thawed = malloc(2 * n->survey_blocks * sizeof *region->thawed);
  if (!region->thawed) out_of_memory();
  region->thawed_count = n->survey_blocks;
  for (size_t at = 0; at < n->survey_blocks; at++) {
    word block = n->survey_reached[3 * at];
    region->thawed[2 * at] = block;
    region->thawed[2 * at + 1] = n->survey_reached[3 * at + 1];
    COUNT_OF(block) = IMMORTAL;
    HEADER_OF(block) |= FROZEN;
  }
  region->message.root = value;
  if (copies_on) copy_note("`frozen`", copy, 0, 0);
  return 1;
}

word strata_freeze(word value, word copy) {
  Task *me = me_now();
  Region *region = calloc(1, sizeof *region);
  Now *n = now();
  if (!copy || !frozen_in_place(region, value, copy)) {
    Memo memo = {0};
    Memo *outer_memo = n->copy_memo;
    int outer_frozen = n->copy_frozen;
    n->copy_memo = &memo;
    n->copy_frozen = 1;
    region->message = message_of(value, copy, "`frozen`");
    n->copy_memo = outer_memo;
    n->copy_frozen = outer_frozen;
    free(memo.from);
    free(memo.to);
  }
  region->outer = me->regions;
  me->regions = region;
  return (word)region;
}

word strata_frozen_value(word given) { return ((Region *)given)->message.root; }

// A value that leaves a `frozen` block (10.4), copied with the region's blocks it holds, into the running heap: held by the caller.
// A value built in the block leaves it with no copy when it reaches no block of the region's own copy: each word
// of it reaching a block this region froze in place holds that block once more from the region's end, and one an
// outer region froze stays frozen (`frozen_leaves_in_place`, core.memory).
word strata_frozen_copy(word given, word value, word copy) {
  Region *region = (Region *)given;
  if (!copy) return value;
  Now *n = now();
  if (is_block(value) && !poisoning) {
    size_t held_before = region->held_count;
    Memo memo = {0};
    Memo *outer_memo = n->copy_memo;
    void *outer_leaving = n->leaving;
    n->copy_memo = &memo;
    n->leaving = region;
    n->surveying = 1;
    n->freezing = 2;
    n->survey_failed = 0;
    n->survey_blocks = 0;
    n->survey_owned_count = 0;
    n->survey_shared_count = 0;
    ((word (*)(word))copy)(value);
    n->surveying = n->freezing = 0;
    n->leaving = outer_leaving;
    n->copy_memo = outer_memo;
    free(memo.from);
    free(memo.to);
    for (size_t at = 0; at < n->survey_owned_count; at += 2) ((word *)n->survey_owned[at])[1] = n->survey_owned[at + 1];
    word *root = (word *)value;
    int whole = !n->survey_failed && n->survey_owned_count == 0 && (COUNT_OF(root) > 0 || COUNT_OF(root) == IMMORTAL);
    if (whole) {
      if (COUNT_OF(root) > 0) COUNT_OF(root)++;
      if (copies_on) copy_note("the end of a `frozen` block", copy, 0, 0);
      return value;
    }
    region->held_count = held_before;
  }
  n->copy_thaw = 1;
  Message message = message_of(value, copy, "the end of a `frozen` block");
  n->copy_thaw = 0;
  return adopt(&message);
}

word strata_frozen_end(word given, word input) {
  (void)input;
  Task *me = me_now();
  Region *region = (Region *)given;
  for (Region **link = &me->regions; *link; link = &(*link)->outer) {
    if (*link == region) {
      *link = region->outer;
      break;
    }
  }
  for (size_t at = 0; at < region->thawed_count; at++) {
    word block = region->thawed[2 * at];
    HEADER_OF(block) &= ~FROZEN;
    COUNT_OF(block) = (int32_t)region->thawed[2 * at + 1];
  }
  free(region->thawed);
  for (size_t at = 0; at < region->held_count; at++) {
    word block = region->held[at];
    if (!(HEADER_OF(block) & FROZEN)) COUNT_OF(block)++;
  }
  free(region->held);
  message_drop(&region->message);
  free(region);
  return 0;
}

// ---- the start ----

static void tasks_start(void) {
  page_size = (size_t)sysconf(_SC_PAGESIZE);
  task_stack_size = stack_size_given();
  long cores = sysconf(_SC_NPROCESSORS_ONLN);
  const char *given = getenv("STRATA_CARRIERS");
  if (given && atoi(given) > 0) cores = atoi(given);
  const char *seed = getenv("STRATA_DETERMINISTIC_SCHEDULE");
  if (seed && *seed) {
    seeded = 1;
    seed_given = strtoull(seed, NULL, 10);
    seed_state = seed_given * 0x9E3779B97F4A7C15ull + 0x2545F4914F6CDD1Dull;
    if (!seed_state) seed_state = 1;
    cores = 1;
    strata_attention = 1;
    if (getenv("STRATA_SCHEDULE")) atexit(report_schedule);
  }
  if (getenv("STRATA_VIRTUAL_CLOCK")) run.virtual_clock = 1;
  if (getenv("STRATA_COPIES")) {
    copies_on = 1;
    atexit(report_copies);
  }
  if (getenv("STRATA_STALLS")) {
    stalls_on = 1;
    atexit(report_stalls);
  }
  carrier_count = cores < 1 ? 1 : (int)cores;
  carriers = calloc((size_t)carrier_count, sizeof *carriers);
  for (int index = 0; index < carrier_count; index++) carrier_prepare(&carriers[index], index);
  Carrier *first = &carriers[0];
  first->started = 1;
  first->thread = pthread_self();
  first->living = 1;
  this_carrier = first;
#ifdef STRATA_TSAN
  main_task.fiber = __tsan_get_current_fiber();
#endif
  main_task.heap = main_task.heap_now = &main_heap;
  main_task.outside = &main_outside;
  main_task.carrier = first;
  main_task.state = RUNNING;
  main_task.timer_at = -1;
  main_task.deadline = -1;
  main_task.slice = SEEDED_SLICE;
  main_task.ends.before = main_task.ends.after = &main_task.ends;
  main_task.refs = 1;
  run.busy = run.tasks = 1;
  run.all = &main_task;
  first->current = &main_task;
  now_one.task = &main_task;
}
