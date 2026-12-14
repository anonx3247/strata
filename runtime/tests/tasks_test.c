// The C-level tests of the task runtime (tasks.c): each test is a program of
// its own, `tasks_test NAME`, run by run.sh, plain and under the address and
// thread sanitizers. A test prints what it saw on standard output; run.sh
// compares it with what it should be.

#include "../runtime.c"

#include <sys/resource.h>

// What compiled code does at a function entry and a loop's back edge.
#define CHECK() \
  do { \
    if (__atomic_load_n(&strata_attention, __ATOMIC_RELAXED)) strata_attend(); \
  } while (0)

// A closure as compiled code makes one: [0, routine, release, copy, ends, the ends…, plain words…].
// A text of `length` bytes, for the tests: the runtime itself makes no text.
static word text_of(const char *bytes, size_t length) {
  word text = strata_allocate(2 + ((word)length + 7) / 8);
  ((word *)text)[1] = (word)length;
  memcpy(text_bytes(text), bytes, length);
  return text;
}

static word closure_release(word closure) {
  word *c = (word *)closure;
  for (word at = 0; at < c[4]; at++) strata_resource_drop(c[5 + at]);
  return 0;
}

static word closure_copy(word closure) {
  word *c = (word *)closure;
  for (word at = 0; at < c[4]; at++) c[5 + at] = strata_resource_copy(c[5 + at]);
  return 0;
}

static word closure(word (*routine)(word), int ends, int plains, ...) {
  word block = strata_allocate(5 + ends + plains);
  word *c = (word *)block;
  c[1] = (word)routine;
  c[2] = (word)closure_release;
  c[3] = (word)closure_copy;
  c[4] = ends;
  va_list given;
  va_start(given, plains);
  for (int at = 0; at < ends + plains; at++) c[5 + at] = va_arg(given, word);
  va_end(given);
  // the closure holds the ends it captured
  for (int at = 0; at < ends; at++) strata_dup(c[5 + at]);
  return block;
}

#define END(c, at) (((word *)(c))[5 + (at)])
#define PLAIN(c, at) (((word *)(c))[5 + ((word *)(c))[4] + (at)])

enum { ANYWHERE = -1, HERE = -2, OWN_THREAD = -3 };

static word spawn_with(word scope, word c, word placement, word stack) {
  word task = strata_task_spawn(scope, c, 0, 0, 0, stack, placement, 0);
  strata_drop_closure(c);
  return task;
}

static word spawn(word scope, word c) { return spawn_with(scope, c, ANYWHERE, 0); }

static word supervised_failure(word message, word length, word trace, word trace_length) {
  (void)trace;
  (void)trace_length;
  printf("supervised: %.*s\n", (int)length, (const char *)message);
  return -1;
}

static word spawn_supervised(word scope, word c) {
  word task = strata_task_spawn(scope, c, 0, 0, (word)supervised_failure, 0, ANYWHERE, 1);
  strata_drop_closure(c);
  return task;
}

// The words of a channel's end (core.pages' `END_WORDS`).
#define END_WORDS 6

static int64_t clock_ns(void) { return real_now(); }

static word receive(word receiver, int *ended) {
  if (!strata_channel_receive(receiver)) {
    *ended = 1;
    return 0;
  }
  *ended = 0;
  return strata_channel_received();
}

// ---- spawn and await ----

static word sum_to(word c) {
  word total = 0;
  for (word at = 1; at <= PLAIN(c, 0); at++) {
    CHECK();
    total += at;
  }
  return total;
}

static void test_spawn_await(void) {
  word scope = strata_scope_begin();
  word tasks[10];
  for (int at = 0; at < 10; at++) tasks[at] = spawn(scope, closure(sum_to, 0, 1, (word)(at * 1000)));
  word total = 0;
  for (int at = 0; at < 10; at++) total += strata_task_await(tasks[at]);
  // a task never awaited still runs to its end before its scope ends
  spawn(scope, closure(sum_to, 0, 1, (word)5));
  strata_scope_end(scope);
  printf("total %lld\n", (long long)total);
}

// ---- ping-pong ----

static word ponger(word c) {
  int ended;
  for (;;) {
    word value = receive(END(c, 0), &ended);
    if (ended) return 0;
    strata_channel_send(END(c, 1), value + 1, 0);
  }
}

static void ping_pong(word placement, const char *label, int rounds) {
  word to_receiver = strata_allocate(END_WORDS), to = strata_channel_new(0, 0, strata_allocate(END_WORDS), to_receiver);
  word back_receiver = strata_allocate(END_WORDS), back = strata_channel_new(0, 0, strata_allocate(END_WORDS), back_receiver);
  word scope = strata_scope_begin();
  spawn_with(scope, closure(ponger, 2, 0, to_receiver, back), placement, 0);
  int ended;
  word value = 0;
  int64_t start = clock_ns();
  for (int at = 0; at < rounds; at++) {
    strata_channel_send(to, value, 0);
    value = receive(back_receiver, &ended);
  }
  int64_t took = clock_ns() - start;
  strata_sender_close(to);
  strata_scope_end(scope);
  printf("ping-pong %s: %lld\n", label, (long long)value);
  if (getenv("MEASURE")) fprintf(stderr, "measure: round trip %s %.2f us\n", label, took / 1000.0 / rounds);
  strata_resource_drop(to);
  strata_resource_drop(to_receiver);
  strata_resource_drop(back);
  strata_resource_drop(back_receiver);
}

static void test_ping_pong(void) {
  ping_pong(HERE, "here", 100000);
  ping_pong(ANYWHERE, "anywhere", 20000);
}

// ---- a pipeline with a closed channel ----

static word producer(word c) {
  for (word at = 1; at <= 1000; at++) {
    // a block, copied for the receiver
    word text = text_of("abcdefghijklmnopqrstuvwxyz", (size_t)(at % 26) + 1);
    strata_channel_send(END(c, 0), text, (word)strata_copy_leaf);
    strata_drop(text);
  }
  return 0;
}

static word doubler(word c) {
  int ended;
  word count = 0;
  for (;;) {
    word text = receive(END(c, 0), &ended);
    if (ended) break;
    strata_channel_send(END(c, 1), text_length(text) * 2, 0);
    strata_drop(text);
    count++;
  }
  return count;
}

static void test_pipeline(void) {
  word first_receiver = strata_allocate(END_WORDS), first = strata_channel_new(4, 0, strata_allocate(END_WORDS), first_receiver);
  word second_receiver = strata_allocate(END_WORDS), second = strata_channel_new(0, 0, strata_allocate(END_WORDS), second_receiver);
  word scope = strata_scope_begin();
  // the producers' copies close when they end; the stage's copy of `second` when it ends
  for (int at = 0; at < 3; at++) spawn(scope, closure(producer, 1, 0, first));
  word stage = spawn(scope, closure(doubler, 2, 0, first_receiver, second));
  strata_sender_close(first);
  strata_sender_close(second);
  word total = 0, count = 0;
  int ended;
  for (;;) {
    word value = receive(second_receiver, &ended);
    if (ended) break;
    total += value;
    count++;
  }
  printf("pipeline: %lld values, total %lld, stage saw %lld\n", (long long)count, (long long)total, (long long)strata_task_await(stage));
  strata_scope_end(scope);
  // a send with no receiver left
  strata_resource_drop(first_receiver);
  word lonely_receiver = strata_allocate(END_WORDS), lonely = strata_channel_new(1, 0, strata_allocate(END_WORDS), lonely_receiver);
  strata_resource_drop(lonely_receiver);
  printf("send with no receiver: %lld\n", (long long)strata_channel_send(lonely, 5, 0));
  strata_sender_close(lonely);
  strata_resource_drop(lonely);
  strata_resource_drop(first);
  strata_resource_drop(second);
  strata_resource_drop(second_receiver);
}

// ---- select ----

static word late_sender(word c) {
  strata_time_sleep(strata_time_now() + 30 * 1000000);
  strata_channel_send(END(c, 0), 7, 0);
  return 0;
}

static void test_select(void) {
  word quiet_receiver = strata_allocate(END_WORDS), quiet = strata_channel_new(0, 0, strata_allocate(END_WORDS), quiet_receiver);
  // nothing comes: the deadline's arm (1) wins
  int64_t start = clock_ns();
  strata_select_begin();
  strata_channel_receive(quiet_receiver);
  strata_select_arm(0);
  strata_select_deadline(strata_time_now() + 20 * 1000000);
  strata_select_arm(1);
  word chosen = strata_select_wait();
  int64_t waited = (clock_ns() - start) / 1000000;
  printf("select timeout: arm %lld, waited enough %d\n", (long long)chosen, waited >= 19);
  // a send arm and a receive arm: the receiver of `out` is the other task, which sends on `quiet` late
  word out_receiver = strata_allocate(END_WORDS), out = strata_channel_new(0, 0, strata_allocate(END_WORDS), out_receiver);
  word scope = strata_scope_begin();
  spawn(scope, closure(late_sender, 1, 0, quiet));
  strata_select_begin();
  strata_channel_receive(quiet_receiver);
  strata_select_arm(0);
  strata_channel_send(out, 99, 0);  // nobody takes it
  strata_select_arm(1);
  chosen = strata_select_wait();
  printf("select: arm %lld outcome %lld value %lld\n", (long long)chosen, (long long)strata_select_outcome(), (long long)strata_channel_received());
  strata_scope_end(scope);
  // a send arm whose receiver has gone is ready, with no receiver
  strata_resource_drop(out_receiver);
  strata_select_begin();
  strata_channel_send(out, 1, 0);
  strata_select_arm(0);
  chosen = strata_select_wait();
  printf("select send, no receiver: arm %lld outcome %lld\n", (long long)chosen, (long long)strata_select_outcome());
  strata_sender_close(quiet);
  strata_sender_close(out);
  strata_resource_drop(quiet);
  strata_resource_drop(quiet_receiver);
  strata_resource_drop(out);
}

// ---- race with cancellation ----

static int64_t spun;

static word spin_forever(word c) {
  (void)c;
  for (;;) {
    CHECK();
    __atomic_add_fetch(&spun, 1, __ATOMIC_RELAXED);
  }
  return 0;
}

static word wait_forever(word c) {
  int ended;
  receive(END(c, 0), &ended);
  return 1;
}

static word sleep_then(word c) {
  strata_time_sleep(strata_time_now() + PLAIN(c, 0) * 1000000);
  return PLAIN(c, 1);
}

static word nested_spinner(word c) {
  (void)c;
  word scope = strata_scope_begin();
  spawn(scope, closure(spin_forever, 0, 0));
  strata_scope_end(scope);
  return 0;
}

static void test_race(void) {
  word never_receiver = strata_allocate(END_WORDS), never = strata_channel_new(0, 0, strata_allocate(END_WORDS), never_receiver);
  word race = strata_race_begin();
  word arms[4];
  arms[0] = spawn_with(race, closure(spin_forever, 0, 0), HERE, 0);
  arms[1] = spawn(race, closure(wait_forever, 1, 0, never_receiver));
  arms[2] = spawn(race, closure(nested_spinner, 0, 0));
  arms[3] = spawn(race, closure(sleep_then, 0, 2, (word)10, (word)42));
  word winner = strata_race_wait(race);
  printf("race: winner %lld value %lld, spinner ran %d\n", (long long)winner, (long long)strata_task_await(arms[winner]), spun > 0);
  strata_scope_end(race);
  // a deadline wins over arms that never end
  race = strata_race_begin();
  spawn(race, closure(wait_forever, 1, 0, never_receiver));
  spawn(race, closure(sleep_then, 0, 2, (word)1000, (word)1));
  strata_race_deadline(race, strata_time_now() + 15 * 1000000);
  winner = strata_race_wait(race);
  printf("race deadline: winner %lld\n", (long long)winner);
  strata_scope_end(race);
  strata_sender_close(never);
  strata_resource_drop(never);
  strata_resource_drop(never_receiver);
}

// ---- supervised tasks ----

word panics(word c) {
  (void)c;
  strata_time_sleep(strata_time_now() + 1000000);
  fail("the child gave up");
  return 0;
}

static word starts_a_panicking_child(word c) {
  word scope = strata_scope_begin();
  spawn(scope, closure(spin_forever, 0, 0));
  spawn(scope, closure(panics, 0, 0));
  spawn(scope, closure(wait_forever, 1, 0, END(c, 0)));
  strata_scope_end(scope);
  return 5;
}

static word recurse(word depth) {
  volatile char room[512];
  room[0] = (char)depth;
  return recurse(depth + 1) + room[0];
}

static word overflows(word c) {
  (void)c;
  return recurse(0);
}

static void test_supervised(void) {
  word never_receiver = strata_allocate(END_WORDS), never = strata_channel_new(0, 0, strata_allocate(END_WORDS), never_receiver);
  word scope = strata_scope_begin();
  word bad = spawn_supervised(scope, closure(starts_a_panicking_child, 1, 0, never_receiver));
  word good = spawn(scope, closure(sleep_then, 0, 2, (word)5, (word)8));
  word deep = strata_task_spawn(scope, closure(overflows, 0, 0), 0, 0, (word)supervised_failure, 1 << 16, ANYWHERE, 1);
  printf("supervised gives %lld, sibling gives %lld\n", (long long)strata_task_await(bad), (long long)strata_task_await(good));
  printf("overflow gives %lld\n", (long long)strata_task_await(deep));
  strata_scope_end(scope);
  strata_sender_close(never);
  strata_resource_drop(never);
  strata_resource_drop(never_receiver);
}

// ---- a panic outside a supervised task ends the program ----

static void test_panic(void) {
  word scope = strata_scope_begin();
  spawn(scope, closure(spin_forever, 0, 0));
  spawn(scope, closure(panics, 0, 0));
  strata_scope_end(scope);
  printf("not reached\n");
}

// ---- a deadlock ----

word awaits_the_channel(word c) {
  int ended;
  receive(END(c, 0), &ended);
  return 0;
}

static void test_deadlock(void) {
  word receiver = strata_allocate(END_WORDS), channel = strata_channel_new(0, 0, strata_allocate(END_WORDS), receiver);
  word scope = strata_scope_begin();
  spawn(scope, closure(awaits_the_channel, 1, 0, receiver));
  // the main task holds the sender and waits for the scope: nobody can send
  strata_scope_end(scope);
  printf("not reached %lld\n", (long long)channel);
}

// ---- time ----

static void test_virtual_clock(void) {
  strata_time_virtual();
  word start = strata_time_now();
  word scope = strata_scope_begin();
  word a = spawn(scope, closure(sleep_then, 0, 2, (word)5000, (word)2));
  word b = spawn(scope, closure(sleep_then, 0, 2, (word)3000, (word)1));
  word total = strata_task_await(a) + strata_task_await(b);
  strata_scope_end(scope);
  int64_t real = clock_ns();
  strata_time_sleep(strata_time_now() + (word)60 * 1000000000);
  printf("virtual: %lld, %lld ms passed, real time short %d\n", (long long)total, (long long)((strata_time_now() - start) / 1000000), clock_ns() - real < 1000000000);
}

// ---- several carriers and placement ----

static word stays(word c) {
  int index = this_carrier->index;
  int moved = 0;
  for (int round = 0; round < 200; round++) {
    strata_task_yield();
    strata_time_sleep(strata_time_now() + 10000);
    moved |= this_carrier->index != index;
  }
  return moved ? -1 : index == (int)(PLAIN(c, 0) % carrier_count) ? 1 : 0;
}

static void test_carriers(void) {
  word scope = strata_scope_begin();
  word count = strata_task_carriers();
  word tasks[16];
  for (word at = 0; at < 16; at++) tasks[at] = spawn_with(scope, closure(stays, 0, 1, at), at, 0);
  word good = 0;
  for (int at = 0; at < 16; at++) good += strata_task_await(tasks[at]) == 1;
  strata_scope_end(scope);
  printf("carriers %d: %lld of 16 kept their carrier\n", count >= 4, (long long)good);
}

// ---- a task with a thread of its own ----

static word own_thread(word c) {
  (void)c;
  usleep(20000);
  return this_carrier->own;
}

static word note_progress(word c) {
  (void)c;
  word steps = 0;
  for (int at = 0; at < 10; at++) {
    strata_time_sleep(strata_time_now() + 1000000);
    steps++;
  }
  return steps;
}

static void test_own_thread(void) {
  word scope = strata_scope_begin();
  word own = spawn_with(scope, closure(own_thread, 0, 0), OWN_THREAD, 0);
  word other = spawn_with(scope, closure(note_progress, 0, 0), HERE, 0);
  printf("own thread %lld, other %lld\n", (long long)strata_task_await(own), (long long)strata_task_await(other));
  strata_scope_end(scope);
}

// ---- blocking calls and descriptors ----

static word nap(word milliseconds) {
  usleep((useconds_t)milliseconds * 1000);
  return milliseconds + 1;
}

static word blocks(word c) {
  (void)c;
  word arguments[1] = {30};
  return strata_blocking_call((word)nap, (word)arguments, 1);
}

static word writes_later(word c) {
  strata_time_sleep(strata_time_now() + 10 * 1000000);
  if (write((int)PLAIN(c, 0), "x", 1) != 1) return 0;
  return 1;
}

static char blocking_order[16];
static int blocking_order_at;

static word blocks_for(word c) {
  word arguments[1] = {PLAIN(c, 0)};
  word result = strata_blocking_call((word)nap, (word)arguments, 1);
  blocking_order[__atomic_fetch_add(&blocking_order_at, 1, __ATOMIC_RELAXED)] = (char)('0' + PLAIN(c, 0) % 10);
  return result;
}

// Blocking calls free their carrier even with one task on it, and under a seed they end in an order the seed alone decides.
static void test_blocking_order(void) {
  word alone = strata_blocking_call((word)nap, (word)(word[]){2}, 1);
  word scope = strata_scope_begin();
  word slow = spawn_with(scope, closure(blocks_for, 0, 1, (word)9), HERE, 0);
  word quick = spawn_with(scope, closure(blocks_for, 0, 1, (word)1), HERE, 0);
  word counted = spawn_with(scope, closure(sum_to, 0, 1, (word)100), HERE, 0);
  word total = strata_task_await(slow) + strata_task_await(quick) + strata_task_await(counted);
  strata_scope_end(scope);
  printf("alone %lld, together %lld\n", (long long)alone, (long long)total);
  if (getenv("ORDER")) fprintf(stderr, "order %s\n", blocking_order);
}

static void test_waiting_outside(void) {
  word scope = strata_scope_begin();
  // all on the main carrier: the blocking call parks its task, the other goes on
  word blocked = spawn_with(scope, closure(blocks, 0, 0), HERE, 0);
  word other = spawn_with(scope, closure(note_progress, 0, 0), HERE, 0);
  printf("blocking call gives %lld, the other task made %lld steps\n", (long long)strata_task_await(blocked), (long long)strata_task_await(other));
  int pipe_ends[2];
  if (pipe(pipe_ends) != 0) abort();
  spawn_with(scope, closure(writes_later, 0, 1, (word)pipe_ends[1]), HERE, 0);
  word ready = strata_descriptor_wait(pipe_ends[0], 0, -1);
  word timed = strata_descriptor_wait(pipe_ends[1] + 100, 0, strata_time_now() + 5000000);
  printf("descriptor ready %lld\n", (long long)ready);
  (void)timed;
  strata_scope_end(scope);
  close(pipe_ends[0]);
  close(pipe_ends[1]);
}

// ---- many tasks ----

static void test_many(void) {
  int count = getenv("TASKS") ? atoi(getenv("TASKS")) : 100000;
  word receiver = strata_allocate(END_WORDS), channel = strata_channel_new(0, 0, strata_allocate(END_WORDS), receiver);
  struct rusage before, after;
  getrusage(RUSAGE_SELF, &before);
  int64_t start = clock_ns();
  word scope = strata_scope_begin();
  for (int at = 0; at < count; at++) spawn(scope, closure(wait_forever, 1, 0, receiver));
  int64_t spawned = clock_ns();
  // every task parks on the channel
  strata_time_sleep(strata_time_now() + 200 * 1000000);
  getrusage(RUSAGE_SELF, &after);
  strata_sender_close(channel);
  strata_scope_end(scope);
  printf("many: every task ended\n");
  if (getenv("MEASURE")) {
    fprintf(stderr, "measure: spawn %.2f us each; resident growth %.1f MB for %d parked tasks (%.1f KB each)\n", (spawned - start) / 1000.0 / count, (after.ru_maxrss - before.ru_maxrss) / 1048576.0, count, (after.ru_maxrss - before.ru_maxrss) / 1024.0 / count);
  }
  strata_resource_drop(channel);
  strata_resource_drop(receiver);
}

static word nothing(word c) {
  (void)c;
  return 0;
}

static void test_spawn_cost(void) {
  int count = 100000;
  int64_t start = clock_ns();
  for (int round = 0; round < count / 100; round++) {
    word scope = strata_scope_begin();
    for (int at = 0; at < 100; at++) spawn_with(scope, closure(nothing, 0, 0), HERE, 0);
    strata_scope_end(scope);
  }
  int64_t took = clock_ns() - start;
  printf("spawned %d\n", count);
  if (getenv("MEASURE")) fprintf(stderr, "measure: spawn, run and end of an empty task %.2f us\n", took / 1000.0 / count);
}

// ---- stress: what the seeded scheduler runs with many seeds ----

static word worker(word c) {
  // takes jobs, answers on `results`, and races a short sleep against a receive each tenth job
  int ended;
  word done = 0;
  for (;;) {
    CHECK();
    strata_select_begin();
    strata_channel_receive(END(c, 0));
    strata_select_arm(0);
    strata_select_deadline(strata_time_now() + 50 * 1000000);
    strata_select_arm(1);
    word chosen = strata_select_wait();
    if (chosen == 1) continue;
    if (strata_select_outcome() == 1) break;
    word job = strata_channel_received();
    if (job % 10 == 0) {
      word race = strata_race_begin();
      spawn(race, closure(sleep_then, 0, 2, (word)0, job));
      spawn(race, closure(spin_forever, 0, 0));
      word winner = strata_race_wait(race);
      job = winner == 0 ? job : -1;
      strata_scope_end(race);
    }
    if (strata_channel_send(END(c, 1), job * 2, 0) != 0) break;
    done++;
  }
  (void)ended;
  return done;
}

static void test_stress(void) {
  word jobs_receiver = strata_allocate(END_WORDS), jobs = strata_channel_new(2, 0, strata_allocate(END_WORDS), jobs_receiver);
  word results_receiver = strata_allocate(END_WORDS), results = strata_channel_new(0, 0, strata_allocate(END_WORDS), results_receiver);
  word scope = strata_scope_begin();
  word workers[6];
  for (int at = 0; at < 6; at++) workers[at] = spawn(scope, closure(worker, 2, 0, jobs_receiver, results));
  strata_sender_close(results);
  word sent = 0, total = 0, received = 0;
  int ended;
  char order[64];
  int order_length = 0;
  while (received < 300) {
    strata_select_begin();
    if (sent < 300) {
      strata_channel_send(jobs, sent, 0);
      strata_select_arm(0);
    }
    strata_channel_receive(results_receiver);
    strata_select_arm(sent < 300 ? 1 : 0);
    word chosen = strata_select_wait();
    if (sent < 300 && chosen == 0) {
      sent++;
      continue;
    }
    word value = strata_channel_received();
    if (order_length < 63 && received < 63) order[order_length++] = (char)('a' + value % 26);
    total += value;
    received++;
  }
  order[order_length] = 0;
  strata_sender_close(jobs);
  word done = 0;
  for (int at = 0; at < 6; at++) done += strata_task_await(workers[at]);
  (void)ended;
  strata_scope_end(scope);
  printf("stress: total %lld, jobs done %lld\n", (long long)total, (long long)done);
  if (getenv("ORDER")) fprintf(stderr, "order %s\n", order);
  strata_resource_drop(jobs);
  strata_resource_drop(jobs_receiver);
  strata_resource_drop(results);
  strata_resource_drop(results_receiver);
}

// ---- arenas and frozen values ----

static word reads_frozen(word c) {
  word *list = (word *)PLAIN(c, 0);
  word total = 0;
  for (int at = 0; at < 3; at++) total += text_length(list[at]);
  return total;
}

static word copy_list(word value) {
  word copy = strata_copy_start(value);
  if (!copy) return strata_copy_found();
  for (int at = 0; at < 3; at++) ((word *)copy)[at] = strata_copy_leaf(((word *)copy)[at]);
  return copy;
}

static word release_list(word value) {
  if (!strata_release(value)) return 0;
  for (int at = 0; at < 3; at++) strata_drop(((word *)value)[at]);
  strata_free(value);
  return 0;
}

// One more holder of a value: the value.
static word held(word value) {
  strata_dup(value);
  return value;
}

// ---- a task's value given with its heap ----

static word made_list[2];

// [one, three, one], the first and third one block; with `PLAIN(c, 0)` a block left live beside it.
static word makes_list(word c) {
  word one = text_of("one", 3);
  word list = strata_allocate(3);
  ((word *)list)[0] = held(one);
  ((word *)list)[1] = text_of("three", 5);
  ((word *)list)[2] = one;
  if (PLAIN(c, 0)) strata_allocate(1);
  made_list[PLAIN(c, 0)] = list;
  return list;
}

static void test_value_handed(void) {
  word scope = strata_scope_begin();
  word alone_closure = closure(makes_list, 0, 1, (word)0), beside_closure = closure(makes_list, 0, 1, (word)1);
  word alone = strata_task_spawn(scope, alone_closure, (word)copy_list, (word)release_list, 0, 0, ANYWHERE, 0);
  word beside = strata_task_spawn(scope, beside_closure, (word)copy_list, (word)release_list, 0, 0, ANYWHERE, 0);
  strata_drop_closure(alone_closure);
  strata_drop_closure(beside_closure);
  word taken = strata_task_take(alone);
  word awaited = strata_task_await(beside);
  word *list = (word *)taken;
  printf("all its heap held: no copy %d, held once %d, one block %d, %.*s\n", taken == made_list[0], COUNT_OF(list) == 1, list[0] == list[2], (int)text_length(list[1]), text_bytes(list[1]));
  printf("a block beside it: copied %d\n", awaited != made_list[1]);
  strata_drop(taken);
  strata_scope_end(scope);
}

// The list of `makes_list` holding the closure's capture `PLAIN(c, 0)` twice, after `PLAIN(c, 1)` blocks of garbage.
static word makes_holding(word c) {
  for (word at = 0; at < PLAIN(c, 1); at++) strata_drop(text_of("garbage, freed before the end", 29));
  word list = strata_allocate(3);
  ((word *)list)[0] = held(PLAIN(c, 0));
  ((word *)list)[1] = text_of("three", 5);
  ((word *)list)[2] = held(PLAIN(c, 0));
  made_list[PLAIN(c, 1) != 0] = list;
  return list;
}

static word drop_word(word value) { return strata_drop(value); }

// A closure's copy routine whose first plain word is a capture the scope shares.
static word sharing_copy(word c) {
  PLAIN(c, 0) = strata_share(PLAIN(c, 0), (word)strata_copy_leaf, (word)drop_word);
  return 0;
}

static word sharing_closure(word (*routine)(word), word shared, word garbage) {
  word c = closure(routine, 0, 2, shared, garbage);
  ((word *)c)[3] = (word)sharing_copy;
  return c;
}

// A value that is all its heap holds is given with it; one whose heap is mostly free blocks is compacted into one
// chunk first. Each holds a capture the scope shares twice, which its awaiter counts.
static void test_value_compacted(void) {
  word shared = text_of("shared", 6);
  word scope = strata_scope_begin();
  word handed_closure = sharing_closure(makes_holding, shared, 0), compacted_closure = sharing_closure(makes_holding, shared, 1000);
  word handed = strata_task_spawn(scope, handed_closure, (word)copy_list, (word)release_list, 0, 0, ANYWHERE, 0);
  word compacted = strata_task_spawn(scope, compacted_closure, (word)copy_list, (word)release_list, 0, 0, ANYWHERE, 0);
  strata_drop_closure(handed_closure);
  strata_drop_closure(compacted_closure);
  word first = strata_task_take(handed), second = strata_task_take(compacted);
  word *a = (word *)first, *b = (word *)second;
  printf("given: no copy %d, holds the capture %d; compacted: copied %d, holds the capture %d, held once %d, %.*s\n", first == made_list[0], a[0] == shared && a[2] == shared, second != made_list[1], b[0] == shared && b[2] == shared, COUNT_OF(b) == 1, (int)text_length(b[1]), text_bytes(b[1]));
  printf("while shared: not counted by the tasks %d\n", IS_SHARED(COUNT_OF(shared)));
  strata_scope_end(scope);
  printf("after the scope: holders %lld\n", (long long)COUNT_OF(shared));
  release_list(first);
  release_list(second);
  printf("after the values: holders %lld\n", (long long)COUNT_OF(shared));
  strata_drop(shared);
}

static word reads_text(word c) { return text_length(PLAIN(c, 0)); }

// Two scopes of one task share two values, each its own: a holder the task takes counts in the scope sharing the block.
static void test_nested_sharing(void) {
  word outer_text = text_of("outer", 5), inner_text = text_of("inner!", 6);
  word outer = strata_scope_begin();
  word one = spawn(outer, sharing_closure(reads_text, outer_text, 0));
  word inner = strata_scope_begin();
  word two = spawn(inner, sharing_closure(reads_text, inner_text, 0));
  word outer_held = held(outer_text), inner_held = held(inner_text);
  printf("two marks %d; read %lld\n", COUNT_OF(outer_text) != COUNT_OF(inner_text), (long long)strata_task_await(two));
  strata_scope_end(inner);
  printf("inner ended: inner holders %lld, outer still shared %d\n", (long long)COUNT_OF(inner_text), IS_SHARED(COUNT_OF(outer_text)));
  printf("read %lld\n", (long long)strata_task_await(one));
  strata_scope_end(outer);
  printf("outer ended: outer holders %lld\n", (long long)COUNT_OF(outer_text));
  strata_drop(outer_held);
  strata_drop(inner_held);
  strata_drop(outer_text);
  strata_drop(inner_text);
}

static void test_memory_regions(void) {
  word outside = text_of("kept", 4);
  word arena = strata_arena_begin(0);
  word inside = 0;
  for (int at = 0; at < 1000; at++) {
    if (inside) strata_drop(inside);
    inside = text_of("made in the arena", 17);
  }
  word out = strata_arena_copy(arena, inside, (word)strata_copy_leaf);
  strata_drop(inside);
  strata_arena_end(arena);
  printf("arena: %.*s, outside %.*s\n", (int)text_length(out), text_bytes(out), (int)text_length(outside), text_bytes(outside));
  strata_drop(out);
  // a frozen list whose first and third elements are one block: copied once
  word shared = text_of("one", 3);
  word list = strata_allocate(3);
  ((word *)list)[0] = held(shared);
  ((word *)list)[1] = text_of("three", 5);
  ((word *)list)[2] = held(shared);
  word region = strata_freeze(list, (word)copy_list);
  word frozen = strata_frozen_value(region);
  word scope = strata_scope_begin();
  word reader = strata_task_spawn(scope, closure(reads_frozen, 0, 1, frozen), 0, 0, 0, 0, ANYWHERE, 0);
  printf("frozen: read %lld, one block %d, never counted %d\n", (long long)strata_task_await(reader), ((word *)frozen)[0] == ((word *)frozen)[2], COUNT_OF(frozen) == IMMORTAL);
  strata_scope_end(scope);
  strata_frozen_end(region, 0);
  strata_drop(((word *)list)[0]);
  strata_drop(((word *)list)[1]);
  strata_drop(((word *)list)[2]);
  strata_free(list);
  strata_drop(shared);
  strata_drop(outside);
}

typedef struct {
  const char *name;
  void (*run)(void);
} Test;

static const Test tests[] = {
    {"spawn_await", test_spawn_await},
    {"ping_pong", test_ping_pong},
    {"pipeline", test_pipeline},
    {"select", test_select},
    {"race", test_race},
    {"supervised", test_supervised},
    {"panic", test_panic},
    {"deadlock", test_deadlock},
    {"virtual_clock", test_virtual_clock},
    {"carriers", test_carriers},
    {"own_thread", test_own_thread},
    {"waiting_outside", test_waiting_outside},
    {"blocking_order", test_blocking_order},
    {"many", test_many},
    {"spawn_cost", test_spawn_cost},
    {"stress", test_stress},
    {"memory_regions", test_memory_regions},
    {"value_handed", test_value_handed},
    {"value_compacted", test_value_compacted},
    {"nested_sharing", test_nested_sharing},
};

int main(int argc, char **argv) {
  strata_start(argc, argv);
  if (argc < 2) {
    for (size_t at = 0; at < sizeof tests / sizeof *tests; at++) printf("%s\n", tests[at].name);
    return 0;
  }
  for (size_t at = 0; at < sizeof tests / sizeof *tests; at++) {
    if (strcmp(tests[at].name, argv[1]) == 0) {
      tests[at].run();
      fflush(stdout);
      return 0;
    }
  }
  fprintf(stderr, "no test %s\n", argv[1]);
  return 2;
}
