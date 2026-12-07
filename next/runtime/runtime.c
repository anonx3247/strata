// The C runtime of Strata-next: counted blocks, and what core.runtime declares.
// Compiled code reaches it only through those declarations and the count
// operations of the mid-level IR.
// Every value is a 64-bit word, and every function here takes and gives words.
// A text is the address of a block: a header word, the length in bytes, then
// the bytes. A truth value is 0 or 1.
// A function here borrows the values it is given, and the caller holds the
// value it is given back.

#if defined(__linux__)
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <ftw.h>
#include <execinfo.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef int64_t word;
typedef __int128 wide;

// What the running task has: its memory, what it keeps between calls of the
// functions that reach outside, and the copy under way (tasks.c). One thread
// runs a program until a second carrier starts; from then on each thread has
// its own.
typedef struct Links {
  struct Links *before, *after;
} Links;

typedef struct {
  word value;
  word (*routine)(word);
} put_aside;

#define SIZE_CLASSES 64

// A task's memory (SPEC.md 9.12, 10.1): chunks it cuts small blocks from, the
// free blocks of each size, and the blocks that have memory of their own (a
// large one, or one that came from another task). An arena (10.3) is a heap
// inside its task's, `outer`.
typedef struct Heap {
  word *chunk_at, *chunk_end;
  word *chunks;
  size_t chunk_words;
  Links apart;
  word *free_lists[SIZE_CLASSES];
  size_t live_blocks, live_words, peak_words, heap_words, allocated_blocks;
  struct Heap *outer;
  word depth;
  put_aside *aside;
  size_t aside_count, aside_room, release_depth;
  int releasing_aside;
} Heap;

// Bytes the runtime keeps between calls for a task: no block, so no heap (an arena's least of all) holds them.
typedef struct {
  char *bytes;
  size_t size;
} Kept;

typedef struct {
  Kept last_error, run_output, run_errors;
  char **run_arguments;
  size_t run_count, run_room;
  char *run_folder;
  char **folder_names;
  word folder_count;
} Outside;

struct Task;
struct Message;
struct Memo;
struct Scope;
static void shared_count(word value, word change);

typedef struct {
  Heap *heap;
  Outside *outside;
  struct Task *task;
  struct Message *copy_to;
  struct Memo *copy_memo;
  word copy_answer;
  int copy_frozen;
  int copy_thaw;  // the copy under way takes a frozen region's blocks too: the value leaves its `frozen` block
  int sharing;
  struct Scope *share_scope;
} Now;

static Heap main_heap;
static Outside main_outside;
static Now now_one = {.heap = &main_heap, .outside = &main_outside};
static __thread Now now_mine;
static int several_threads;

static inline Now *now(void) { return several_threads ? &now_mine : &now_one; }

static int count_sites;
static void list_sites(void);
static void report_memory(void);
static void report_counts(void);
static void tasks_start(void);
static void outside_call(void (*work)(void *), void *argument);
static void task_panic(const char *message, size_t length) __attribute__((noreturn));
static int task_fault(void *address, void *context);
static void leave_program(int code) __attribute__((noreturn));
static int poisoning, listing_leaks, ended_early;
static char *stack_top;
static int started_argc;
static char **started_argv;

// A fault of the machine is a panic too: a stack too deep (an address near
// the stack's own), or an address that is no value's. A task's stack ends at a
// guard page (SPEC.md 9.10): a touch of it is that task's panic.
static void on_fault(int signal_number, siginfo_t *info, void *context) {
  (void)signal_number;
  if (task_fault(info->si_addr, context)) return;
  fflush(stdout);
  char *address = (char *)info->si_addr;
  long distance = (long)(stack_top - address);
  static const char deep[] = "panic: the stack is too deep\n";
  static const char wild[] = "panic: a memory fault: an address is not a value's\n";
  if (distance >= 0 && distance < ((long)1 << 31)) {
    if (write(2, deep, sizeof deep - 1) < 0) {}
  } else {
    if (write(2, wild, sizeof wild - 1) < 0) {}
    void *frames[48];
    backtrace_symbols_fd(frames, backtrace(frames, 48), 2);
  }
  _exit(3);
}

static char fault_stack[1 << 16];

static void heap_start(Heap *heap, Heap *outer, size_t chunk_words) {
  memset(heap, 0, sizeof *heap);
  heap->apart.before = heap->apart.after = &heap->apart;
  heap->chunk_words = chunk_words;
  heap->outer = outer;
  heap->depth = outer ? outer->depth + 1 : 0;
}

void strata_start(int argc, char **argv) {
  started_argc = argc;
  started_argv = argv;
  heap_start(&main_heap, NULL, (size_t)1 << 20);
  stack_t alternate = {.ss_sp = fault_stack, .ss_size = sizeof fault_stack, .ss_flags = 0};
  sigaltstack(&alternate, NULL);
  if (getenv("STRATA_POISON")) poisoning = 1;
  if (getenv("STRATA_LEAKS")) listing_leaks = 1;
  if (getenv("STRATA_MEMORY") || listing_leaks) atexit(report_memory);
  if (getenv("STRATA_COUNTS")) atexit(report_counts);
  if (getenv("STRATA_ALLOCATIONS")) {
    count_sites = 1;
    atexit(list_sites);
  }
  stack_top = (char *)&argc;
  struct sigaction action = {0};
  action.sa_sigaction = on_fault;
  action.sa_flags = SA_ONSTACK | SA_SIGINFO;
  sigaction(SIGSEGV, &action, NULL);
  sigaction(SIGBUS, &action, NULL);
  tasks_start();
}

#include <dlfcn.h>

// The routine an address is in, as `dladdr` gives it. On Linux `dladdr` knows
// only the names a program exports, so they come from the symbol table of
// the program's own file, read once and sorted by address.
#if defined(__linux__)
#include <elf.h>
#include <fcntl.h>
#include <link.h>
#include <pthread.h>
#include <sys/mman.h>

typedef struct {
  uintptr_t start, size;
  const char *name;
} ProgramRoutine;

static ProgramRoutine *program_routines;
static size_t program_routine_count;
static uintptr_t program_base;
static pthread_once_t program_routines_once = PTHREAD_ONCE_INIT;

static int by_start(const void *left, const void *right) {
  uintptr_t a = ((const ProgramRoutine *)left)->start, b = ((const ProgramRoutine *)right)->start;
  return a < b ? -1 : a > b;
}

// The first object listed is the program itself.
static int program_base_of(struct dl_phdr_info *info, size_t size, void *given) {
  (void)size;
  (void)given;
  program_base = info->dlpi_addr;
  return 1;
}

static void read_program_routines(void) {
  int file = open("/proc/self/exe", O_RDONLY | O_CLOEXEC);
  if (file < 0) return;
  struct stat status;
  char *image = fstat(file, &status) == 0 ? mmap(NULL, (size_t)status.st_size, PROT_READ, MAP_PRIVATE, file, 0) : MAP_FAILED;
  close(file);
  if (image == MAP_FAILED) return;
  ElfW(Ehdr) *header = (ElfW(Ehdr) *)image;
  ElfW(Shdr) *sections = (ElfW(Shdr) *)(image + header->e_shoff);
  for (int at = 0; at < header->e_shnum; at++) {
    if (sections[at].sh_type != SHT_SYMTAB) continue;
    ElfW(Sym) *symbols = (ElfW(Sym) *)(image + sections[at].sh_offset);
    size_t count = sections[at].sh_size / sizeof(ElfW(Sym));
    const char *names = image + sections[sections[at].sh_link].sh_offset;
    program_routines = malloc(count * sizeof(ProgramRoutine) + 1);
    for (size_t symbol = 0; symbol < count; symbol++) {
      if (ELF64_ST_TYPE(symbols[symbol].st_info) != STT_FUNC || !symbols[symbol].st_size) continue;
      program_routines[program_routine_count++] =
          (ProgramRoutine){symbols[symbol].st_value, symbols[symbol].st_size, names + symbols[symbol].st_name};
    }
    qsort(program_routines, program_routine_count, sizeof(ProgramRoutine), by_start);
    break;
  }
  dl_iterate_phdr(program_base_of, NULL);
}

static int routine_at(const void *address, Dl_info *info) {
  pthread_once(&program_routines_once, read_program_routines);
  uintptr_t at = (uintptr_t)address - program_base;
  size_t low = 0, high = program_routine_count;
  while (low < high) {
    size_t middle = (low + high) / 2;
    if (program_routines[middle].start <= at) low = middle + 1;
    else high = middle;
  }
  if (low == 0 || at - program_routines[low - 1].start >= program_routines[low - 1].size) return 0;
  info->dli_sname = program_routines[low - 1].name;
  info->dli_saddr = (void *)(program_routines[low - 1].start + program_base);
  return 1;
}
#else
static int routine_at(const void *address, Dl_info *info) { return dladdr(address, info); }
#endif

// Whether a routine is the runtime's own, left out of a trace.
static int runtime_routine(const char *name) {
  static const char *const own[] = {"print_trace", "trace_text", "program_frames", "task_panic", "fail", "park", "switch_out", "arms_wait", "stuck_run", "describe_wait", "scope_drain", "outside_call", "yield_now", "task_stop", "message_of", "on_fault", "overflow_landing", "_sigtramp", NULL};
  if (strncmp(name, "strata_", 7) == 0 || strncmp(name, "strata.", 7) == 0 || strncmp(name, "core.", 5) == 0 || strncmp(name, "core:", 5) == 0 || strncmp(name, "std:", 4) == 0) return 1;
  for (int at = 0; own[at]; at++) {
    if (strcmp(name, own[at]) == 0) return 1;
  }
  return 0;
}

// A routine's name as a report shows it: without the id a definition's name carries after a `#`.
static const char *shown(const char *name) {
  static __thread char texts[64][200];
  static __thread int next;
  char *text = texts[next++ & 63];
  size_t length = 0;
  for (const char *at = name; *at && length < 199; at++) {
    if (*at == '#') {
      while (at[1] >= '0' && at[1] <= '9') at++;
      continue;
    }
    text[length++] = *at;
  }
  text[length] = 0;
  return text;
}

// The names of the program's own routines among `frames`, the innermost first, up to the program's or the task's start: how many were put in `names`.
static int program_frames(void **frames, int count, const char **names, int room) {
  int found = 0;
  for (int at = 0; at < count && found < room; at++) {
    Dl_info info;
    // a return address: the call is the instruction before it, in the same routine
    if (!routine_at((char *)frames[at] - 1, &info) || !info.dli_sname) continue;
    const char *name = info.dli_sname;
    if (strcmp(name, "main") == 0 || strcmp(name, "start") == 0 || strcmp(name, "task_main") == 0 || strcmp(name, "strata_boot") == 0) break;
    if (runtime_routine(name)) continue;
    names[found++] = shown(name);
  }
  return found;
}

// The calls that led here, the innermost first, by the names of their
// routines, one a line.
static size_t trace_text(char *text, size_t room, void **frames, int count) {
  const char *names[48];
  int found = program_frames(frames, count, names, 48);
  size_t length = 0;
  text[0] = 0;
  for (int at = 0; at < found; at++) {
    int put = snprintf(text + length, room - length, "  in %s\n", names[at]);
    if (put < 0 || (size_t)put >= room - length) break;
    length += (size_t)put;
  }
  return length;
}

static void print_trace(void) {
  void *frames[48];
  char text[4096];
  int count = backtrace(frames, 48);
  size_t length = trace_text(text, sizeof text, frames, count);
  if (write(2, text, length) < 0) {}
}

static void fail(const char *message) { task_panic(message, strlen(message)); }

// A division by zero: the site the division noted (a build for fuzzing notes
// one) is printed first.
static word noted_site;
word strata_site_show(word site);
static void fail_division(void) {
  word site = noted_site;
  noted_site = 0;
  strata_site_show(site);
  fail("a division by zero");
}


// With STRATA_ALLOCATIONS set, the bytes allocated by each calling routine are
// counted and the largest are listed on standard error when the program ends.
#define SITES 65536
static void *site_address[SITES];
static uint64_t site_bytes[SITES], site_count[SITES];

static void note_site(void *address, size_t bytes) {
  void *key = address;
  size_t at = ((uintptr_t)key >> 2) % SITES;
  while (site_address[at] && site_address[at] != key) at = (at + 1) % SITES;
  site_address[at] = key;
  site_bytes[at] += bytes;
  site_count[at]++;
}

static void list_sites(void) {
  uint64_t total = 0;
  for (size_t at = 0; at < SITES; at++) total += site_bytes[at];
  // the call sites of one routine are added up at its first site
  for (size_t at = 0; at < SITES; at++) {
    Dl_info info;
    if (!site_bytes[at] || !routine_at(site_address[at], &info) || !info.dli_saddr) continue;
    for (size_t other = 0; other < at; other++) {
      Dl_info first;
      if (site_bytes[other] && routine_at(site_address[other], &first) && first.dli_saddr == info.dli_saddr) {
        site_bytes[other] += site_bytes[at];
        site_count[other] += site_count[at];
        site_bytes[at] = 0;
        break;
      }
    }
  }
  fprintf(stderr, "allocated %llu MB in all; the routines that allocated most:\n", (unsigned long long)(total >> 20));
  for (int rank = 0; rank < 30; rank++) {
    size_t best = 0;
    for (size_t at = 0; at < SITES; at++) if (site_bytes[at] > site_bytes[best]) best = at;
    if (!site_bytes[best]) break;
    Dl_info info;
    const char *name = routine_at(site_address[best], &info) && info.dli_sname ? info.dli_sname : "?";
    fprintf(stderr, "%8llu MB %10llu blocks  %s\n", (unsigned long long)(site_bytes[best] >> 20), (unsigned long long)site_count[best], name);
    site_bytes[best] = 0;
  }
}

// Memory (SPEC.md 10.1): every block is counted. A block is a word holding
// its size in words and its marks, a word holding the count of the places that
// hold it, then its words; a value is the address of the first of those.
// Compiled code adds to a count where a place takes a value (`strata_dup`) and
// takes from it where a place lets one go; the block is freed when its count
// reaches 0. One task counts a block, so a count is a plain word. A count of
// -1 is a block that is never counted: the program's own texts, and the blocks
// of a frozen value (10.4).
// Each task has a heap of its own (9.12). Small blocks come from the heap's
// chunks and go back to its list of free blocks of their size. A large block,
// and a block copied for another task, has memory of its own (`APART`): two
// more words before it link it into its heap's list, so that a task's end
// gives all of them back. The mark `depth` of a block is how many arenas were
// open in its task when it was made: a block freed inside an arena goes back
// to the heap it came from.
// STRATA_MEMORY=1 says, when the program ends, how many blocks were never
// freed; STRATA_LEAKS=1 lists them by the routine that allocated them;
// STRATA_POISON=1 fills each freed block with a word that is no value, never
// uses it again, and stops the program when a count of it is touched.
#define CHUNK_WORDS ((size_t)1 << 20)
#define IMMORTAL ((word)-1)
#define FREED ((word)-2)
// The count of a block a scope shares with its tasks (10.5): the tasks read it and count nothing; its own task counts it in the scope's table (tasks.c).
#define SHARED ((word)-3)
#define POISON ((word)0xDEADBEEFDEADBEE0ull)
#define BLOCK_LIMIT ((uint64_t)1 << 20)
#define SIZE_MASK (((word)1 << 40) - 1)
#define APART ((word)1 << 62)
// A block of a frozen region (its count is IMMORTAL, as a static block's is).
#define FROZEN ((word)1 << 61)
#define DEPTH_SHIFT 48
#define DEPTH_OF(header) (((header) >> DEPTH_SHIFT) & 0xFF)

#include <pthread.h>

// What the heaps that ended had, added up under `totals_lock`.
static pthread_mutex_t totals_lock = PTHREAD_MUTEX_INITIALIZER;
static size_t ended_live_blocks, ended_live_words, ended_allocated, ended_peak_words, ended_heap_words;
// Frees that found their heap's tally at 0: a block tallied in another heap than the one it is in. They are reported as live blocks.
static size_t frees_untallied;

// The blocks alive and the call site that allocated each, kept only to list leaks.
static word *leak_blocks;
static void **leak_sites;
static size_t leak_room, leak_count;

static size_t leak_slot(word block) {
  size_t at = ((uintptr_t)block >> 4) * 0x9E3779B97F4A7C15ull >> 20 & (leak_room - 1);
  while (leak_blocks[at] && leak_blocks[at] != block) at = (at + 1) & (leak_room - 1);
  return at;
}

static void leak_note(word block, void *site) {
  pthread_mutex_lock(&totals_lock);
  if (leak_count * 2 >= leak_room) {
    size_t old_room = leak_room;
    word *old_blocks = leak_blocks;
    void **old_sites = leak_sites;
    leak_room = old_room ? old_room * 2 : (size_t)1 << 16;
    leak_blocks = calloc(leak_room, sizeof *leak_blocks);
    leak_sites = calloc(leak_room, sizeof *leak_sites);
    for (size_t at = 0; at < old_room; at++) {
      if (!old_blocks[at]) continue;
      size_t to = leak_slot(old_blocks[at]);
      leak_blocks[to] = old_blocks[at];
      leak_sites[to] = old_sites[at];
    }
    free(old_blocks);
    free(old_sites);
  }
  size_t at = leak_slot(block);
  if (!leak_blocks[at]) leak_count++;
  leak_blocks[at] = block;
  leak_sites[at] = site;
  pthread_mutex_unlock(&totals_lock);
}

// Takes a block out: the entries after it in its run move up, so every one is still found.
static void leak_forget(word block) {
  pthread_mutex_lock(&totals_lock);
  size_t at = leak_slot(block);
  if (leak_blocks[at]) {
    leak_blocks[at] = 0;
    leak_count--;
    for (size_t next = (at + 1) & (leak_room - 1); leak_blocks[next]; next = (next + 1) & (leak_room - 1)) {
      word moved = leak_blocks[next];
      void *site = leak_sites[next];
      leak_blocks[next] = 0;
      size_t to = leak_slot(moved);
      leak_blocks[to] = moved;
      leak_sites[to] = site;
    }
  }
  pthread_mutex_unlock(&totals_lock);
}

word strata_drop(word value);

static void report_memory(void) {
  Heap *heap = &main_heap;
  size_t live_blocks = heap->live_blocks + ended_live_blocks + frees_untallied, live_words = heap->live_words + ended_live_words;
  size_t peak_words = heap->peak_words > ended_peak_words ? heap->peak_words : ended_peak_words;
  fprintf(stderr, "memory: %zu blocks live at the end%s (%zu KB), %zu allocated, peak %zu MB in blocks, %zu MB of chunks\n", live_blocks, ended_early ? ", which an exit inside the program reached" : "", live_words >> 7, heap->allocated_blocks + ended_allocated, peak_words >> 17, (heap->heap_words + ended_heap_words) >> 17);
  if (!listing_leaks || !live_blocks) return;
  // the blocks of one routine are added up at its first block
  size_t *counts = calloc(leak_room, sizeof *counts);
  for (size_t at = 0; at < leak_room; at++) {
    Dl_info info;
    if (!leak_blocks[at]) continue;
    void *routine = routine_at(leak_sites[at], &info) && info.dli_saddr ? info.dli_saddr : leak_sites[at];
    size_t first = at;
    for (size_t other = 0; other < at; other++) {
      Dl_info before;
      if (!counts[other]) continue;
      void *start = routine_at(leak_sites[other], &before) && before.dli_saddr ? before.dli_saddr : leak_sites[other];
      if (start == routine) {
        first = other;
        break;
      }
    }
    counts[first]++;
  }
  fprintf(stderr, "the routines that allocated the blocks never freed:\n");
  for (int rank = 0; rank < 40; rank++) {
    size_t best = 0;
    for (size_t at = 0; at < leak_room; at++) if (counts[at] > counts[best]) best = at;
    if (!counts[best]) break;
    Dl_info info;
    const char *name = routine_at(leak_sites[best], &info) && info.dli_sname ? info.dli_sname : "?";
    fprintf(stderr, "%10zu blocks  %s\n", counts[best], name);
    counts[best] = 0;
  }
  free(counts);
}

// The count operations a program ran, when its LLVM text was built to count
// them (next/tools/count-operations.sh): said with STRATA_COUNTS=1 beside the
// blocks it allocated. One operation in 61 is also charged to the routine it
// is in, and a drop to the release routine of its value's type: the routines
// that count most are listed.
int64_t strata_counted_dups, strata_counted_drops;

#define COUNT_PLACES 16384
typedef struct {
  void *routine;
  int64_t dups, drops, released;
} CountPlace;
static CountPlace count_places[COUNT_PLACES];

static CountPlace *count_place(void *address) {
  Dl_info info;
  void *routine = routine_at(address, &info) && info.dli_saddr ? info.dli_saddr : address;
  size_t at = ((uintptr_t)routine >> 2) * 0x9E3779B97F4A7C15ull >> 20 & (COUNT_PLACES - 1);
  while (count_places[at].routine && count_places[at].routine != routine) at = (at + 1) & (COUNT_PLACES - 1);
  count_places[at].routine = routine;
  return &count_places[at];
}

// What the counted `strata.dup` and `strata.drop` call for each operation on a block.
void strata_count_dup(void) {
  if (++strata_counted_dups % 61) return;
  void *frames[3];
  if (backtrace(frames, 3) == 3) count_place((char *)frames[2] - 1)->dups++;
}

void strata_count_drop(word release) {
  if (++strata_counted_drops % 61) return;
  void *frames[3];
  if (backtrace(frames, 3) == 3) count_place((char *)frames[2] - 1)->drops++;
  count_place((void *)release)->released++;
}

static void count_list(const char *title, int which) {
  fprintf(stderr, "%s\n", title);
  for (int rank = 0; rank < 12; rank++) {
    CountPlace *best = NULL;
    int64_t most = 0;
    for (size_t at = 0; at < COUNT_PLACES; at++) {
      int64_t count = which == 0 ? count_places[at].dups : which == 1 ? count_places[at].drops : count_places[at].released;
      if (count > most) most = count, best = &count_places[at];
    }
    if (!best) break;
    Dl_info info;
    const char *name = routine_at(best->routine, &info) && info.dli_sname ? info.dli_sname : "?";
    int64_t all = which == 0 ? strata_counted_dups : strata_counted_drops;
    fprintf(stderr, "%12lld  %4.1f%%  %s\n", (long long)most * 61, all ? 100.0 * (double)most * 61 / (double)all : 0.0, name);
    if (which == 0) best->dups = 0;
    else if (which == 1) best->drops = 0;
    else best->released = 0;
  }
}

static void report_counts(void) {
  fprintf(stderr, "counts: %lld dups and %lld drops of blocks, %zu blocks allocated\n", (long long)strata_counted_dups, (long long)strata_counted_drops, main_heap.allocated_blocks + ended_allocated);
  if (strata_counted_dups + strata_counted_drops < 6100) return;
  count_list("the routines whose code dups most:", 0);
  count_list("the routines whose code drops most:", 1);
  count_list("the release routines the drops name most:", 2);
}

static void out_of_memory(void) {
  static const char message[] = "panic: out of memory\n";
  if (write(2, message, sizeof message - 1) < 0) {}
  _exit(3);
}

static void tally(Heap *heap, size_t size, word block, void *site) {
  heap->live_blocks++;
  heap->allocated_blocks++;
  heap->live_words += size + 2;
  if (heap->live_words > heap->peak_words) heap->peak_words = heap->live_words;
  if (listing_leaks) leak_note(block, site);
}

// A zeroed block of `size` words with memory of its own, in the list `list` of a heap `depth` arenas deep. Its count is not set.
static word *block_apart(Links *list, size_t size, word depth) {
  word *whole = calloc(size + 4, 8);
  if (!whole) out_of_memory();
  Links *links = (Links *)whole;
  links->after = list;
  links->before = list->before;
  list->before->after = links;
  list->before = links;
  word *block = whole + 4;
  block[-2] = (word)size | APART | (depth << DEPTH_SHIFT);
  return block;
}

// `words` zeroed words, held once.
word strata_allocate(word words) {
  size_t size = (size_t)(words < 1 ? 1 : words);
  Heap *heap = now()->heap;
  if (count_sites) note_site(__builtin_return_address(0), size * 8);
  word *block;
  if (size < SIZE_CLASSES) {
    block = heap->free_lists[size];
    if (block) {
      heap->free_lists[size] = (word *)block[0];
      memset(block, 0, size * 8);
    } else {
      if ((size_t)(heap->chunk_end - heap->chunk_at) < size + 2) {
        size_t room = heap->chunk_words;
        if (heap->chunk_words < CHUNK_WORDS) heap->chunk_words *= 2;
        word *chunk = calloc(room, 8);
        if (!chunk) out_of_memory();
        chunk[0] = (word)heap->chunks;
        heap->chunks = chunk;
        heap->chunk_at = chunk + 1;
        heap->chunk_end = chunk + room;
        heap->heap_words += room;
      }
      block = heap->chunk_at + 2;
      heap->chunk_at += size + 2;
    }
    block[-2] = (word)size | (heap->depth << DEPTH_SHIFT);
  } else {
    block = block_apart(&heap->apart, size, (word)heap->depth);
  }
  block[-1] = 1;
  tally(heap, size, (word)block, __builtin_return_address(0));
  return (word)block;
}

static int is_block(word value) { return !(value & 1) && (uint64_t)value >= BLOCK_LIMIT; }

// Under STRATA_POISON a freed block's first word is the address of the calls that freed it.
#define FREED_FRAMES 8
static void freed_block_used(word value) {
  void **frames = (void **)((word *)value)[0];
  fflush(stdout);
  fprintf(stderr, "a block is used after it was freed by:\n");
  if (poisoning && frames) backtrace_symbols_fd(frames, FREED_FRAMES, 2);
  fail("a block is used after it was freed");
}

// The heap of the running task that a block is in, by the depth its header carries: the heap the block is tallied in and whose lists its memory goes back to. NULL when that heap, an arena, has ended.
static Heap *heap_of(word header) {
  Heap *heap = now()->heap;
  if ((size_t)DEPTH_OF(header) > (size_t)heap->depth) return NULL;
  while ((size_t)heap->depth > (size_t)DEPTH_OF(header)) heap = heap->outer;
  return heap;
}

// Gives a block's memory back. Nothing holds it.
word strata_free(word value) {
  word *block = (word *)value;
  word header = block[-2];
  size_t size = (size_t)(header & SIZE_MASK);
  Heap *heap = heap_of(header);
  if (!heap) {
    // its arena ended with it live, and kept its memory: the totals carry it
    pthread_mutex_lock(&totals_lock);
    ended_live_blocks--;
    ended_live_words -= size + 2;
    pthread_mutex_unlock(&totals_lock);
    if (listing_leaks) leak_forget(value);
    return 0;
  }
  if (heap->live_blocks == 0) {
    frees_untallied++;
  } else {
    heap->live_blocks--;
    heap->live_words -= size + 2;
  }
  if (listing_leaks) leak_forget(value);
  if (poisoning) {
    void **frames = calloc(FREED_FRAMES, sizeof *frames);
    backtrace(frames, FREED_FRAMES);
    block[-1] = FREED;
    for (size_t at = 1; at < size; at++) block[at] = POISON;
    block[0] = (word)frames;
    return 0;
  }
  if (header & APART) {
    Links *links = (Links *)(block - 4);
    links->before->after = links->after;
    links->after->before = links->before;
    free(links);
  } else {
    block[0] = (word)heap->free_lists[size];
    heap->free_lists[size] = block;
  }
  return 0;
}

// Gives back everything a heap has: its task ended, or its arena did. What is
// still live in a heap that ended as its code wrote (`clean`) was never
// freed: it is counted with the blocks live at the program's end.
static void heap_end(Heap *heap, int clean) {
  pthread_mutex_lock(&totals_lock);
  if (clean) {
    ended_live_blocks += heap->live_blocks;
    ended_live_words += heap->live_words;
  }
  ended_allocated += heap->allocated_blocks;
  ended_heap_words += heap->heap_words;
  if (heap->peak_words > ended_peak_words) ended_peak_words = heap->peak_words;
  pthread_mutex_unlock(&totals_lock);
  if (poisoning) return;
  for (Links *links = heap->apart.after; links != &heap->apart;) {
    Links *next = links->after;
    if (listing_leaks && !clean) leak_forget((word)((word *)links + 4));
    free(links);
    links = next;
  }
  for (word *chunk = heap->chunks; chunk;) {
    word *next = (word *)chunk[0];
    free(chunk);
    chunk = next;
  }
  free(heap->aside);
  heap->chunks = NULL;
  heap->aside = NULL;
  heap->apart.before = heap->apart.after = &heap->apart;
}

// One more place holds a value. A word that is no block's address is left alone.
void strata_dup(word value) {
  if (!is_block(value)) return;
  word *count = (word *)value - 1;
  if (*count > 0) ++*count;
  else if (*count == SHARED) shared_count(value, 1);
  else if (*count != IMMORTAL) freed_block_used(value);
}

// One place fewer holds a value: 1 when none is left, and the caller lets go of what the block holds and frees it.
word strata_release(word value) {
  if (!is_block(value)) return 0;
  word *count = (word *)value - 1;
  if (*count > 1) {
    --*count;
    return 0;
  }
  if (*count == 1) return 1;
  if (*count == SHARED) shared_count(value, -1);
  else if (*count != IMMORTAL) freed_block_used(value);
  return 0;
}

// A release routine lets go of what a block holds by calling the routines of
// those values, which call others: a long chain of blocks would be as deep a
// chain of calls. Past RELEASE_DEPTH calls the block is put aside with its
// routine, still held once, and released when the calls under way are done.
#define RELEASE_DEPTH 200

// `strata_release` for a release routine, which gives its own address: 1 when no holder is left and the routine goes on now.
word strata_release_last(word value, word routine) {
  if (!strata_release(value)) return 0;
  Heap *heap = now()->heap;
  if (heap->release_depth >= RELEASE_DEPTH) {
    if (heap->aside_count == heap->aside_room) {
      heap->aside_room = heap->aside_room ? heap->aside_room * 2 : 1024;
      heap->aside = realloc(heap->aside, heap->aside_room * sizeof *heap->aside);
      if (!heap->aside) out_of_memory();
    }
    heap->aside[heap->aside_count++] = (put_aside){value, (word (*)(word))routine};
    return 0;
  }
  heap->release_depth++;
  return 1;
}

// Frees the block a release routine is done with, then releases the blocks put aside when no routine is under way.
word strata_free_last(word value) {
  strata_free(value);
  Heap *heap = now()->heap;
  if (--heap->release_depth > 0 || heap->releasing_aside) return 0;
  heap->releasing_aside = 1;
  while (heap->aside_count > 0) {
    put_aside next = heap->aside[--heap->aside_count];
    next.routine(next.value);
  }
  heap->releasing_aside = 0;
  return 0;
}

// One place fewer holds a value whose block holds no other value: a text, a large `Int`, a buffer of plain words.
word strata_drop(word value) {
  if (strata_release(value)) strata_free(value);
  return 0;
}

// One place fewer holds a closure: its own routine lets go of what it captured.
word strata_drop_closure(word value) {
  if (!strata_release_last(value, (word)strata_drop_closure)) return 0;
  word (*release)(word) = (word (*)(word))((word *)value)[2];
  if (release) release(value);
  return strata_free_last(value);
}

// One place fewer holds a value, by its type's release routine (0: a plain type, nothing to do): what compiled code does at a `Drop`.
static void drop_by(word value, word release) {
  if (!release || !is_block(value)) return;
  ((word (*)(word))release)(value);
}

// A block of its own with the words of another, held once.
word strata_copy_block(word value) {
  word *block = (word *)value;
  size_t size = (size_t)(block[-2] & SIZE_MASK);
  word copy = strata_allocate((word)size);
  memcpy((word *)copy, block, size * 8);
  return copy;
}

// 1 when one place holds a block, so that it can be changed where it is.
word strata_held_once(word value) {
  if (!is_block(value)) return 0;
  if (((word *)value)[-1] == FREED) freed_block_used(value);
  return ((word *)value)[-1] == 1;
}

// A value the caller now holds once more.
static word held(word value) {
  strata_dup(value);
  return value;
}

static word text_length(word text) { return ((word *)text)[1]; }
static char *text_bytes(word text) { return (char *)text + 16; }

// A new text of `length` bytes, zeroed.
static word new_text(word length) {
  word text = strata_allocate(2 + (length + 7) / 8);
  ((word *)text)[1] = length;
  return text;
}

static word text_of(const char *bytes, size_t length) {
  word text = new_text((word)length);
  memcpy(text_bytes(text), bytes, length);
  return text;
}

// A text as a C string, for a call that needs one.
static char *c_string(word text) {
  word length = text_length(text);
  char *copy = malloc((size_t)length + 1);
  if (!copy) fail("out of memory");
  memcpy(copy, text_bytes(text), (size_t)length);
  copy[length] = 0;
  return copy;
}

word strata_exit(word code) {
  ended_early = 1;
  leave_program((int)code);
}

// A panic (SPEC.md 9.2): it ends the program with a message and the calls that
// led to it on standard error, or, inside a supervised task, that task.
word strata_panic(word message) {
  task_panic(text_bytes(message), (size_t)text_length(message));
}

// In a build for fuzzing, a call notes which call it is before it enters a
// routine that checks on entry; the routine takes the note, and shows it when
// one of those checks fails. A division notes its site the same way.
word strata_site_note(word site) { noted_site = site; return 0; }
word strata_site_take(void) { word site = noted_site; noted_site = 0; return site; }
word strata_site_show(word site) {
  if (site) fprintf(stderr, "site %.*s\n", (int)text_length(site), text_bytes(site));
  return 0;
}

// Raw memory.
word strata_load(word address, word offset) { return ((word *)address)[offset]; }
word strata_store(word address, word offset, word value) { ((word *)address)[offset] = value; return 0; }
word strata_load_byte(word address, word offset) { return ((unsigned char *)address)[offset]; }
word strata_store_byte(word address, word offset, word value) { ((unsigned char *)address)[offset] = (unsigned char)value; return 0; }
word strata_copy_bytes(word to, word from, word count) { memmove((char *)to, (char *)from, (size_t)count); return 0; }
word strata_copy_words(word to, word from, word count) { memmove((char *)to, (char *)from, (size_t)count * 8); return 0; }

// A dict's table (core.collections): its room, how many slots are filled,
// then room + slack slots, each 0 or a place plus 1. A list's buffer: its
// count, its room, then its items. A hash's first slot rises with the hash.
static word table_start(word hash, word room) { return hash / (INT64_MAX / room + 1); }

// The first slot from a hash's start that is empty or whose key's hash is not
// below `hash`, or room + slack when there is none.
word strata_table_seek(word table, word hashes, word hash, word slack) {
  const word *slots = (const word *)table, *held_hashes = (const word *)hashes + 2;
  word end = slots[0] + slack;
  for (word at = table_start(hash, slots[0]); at < end; at++) {
    word held = slots[at + 2];
    if (held == 0 || held_hashes[held - 1] >= hash) return at;
  }
  return end;
}

// The first empty slot from `at`, or room + slack when there is none.
word strata_table_free(word table, word at, word slack) {
  const word *slots = (const word *)table;
  word end = slots[0] + slack;
  while (at < end && slots[at + 2] != 0) at++;
  return at;
}

// Writes into `out` the words of the items whose places the table holds, in
// the order of its slots; how many it wrote.
word strata_table_gather(word table, word slack, word items, word out) {
  const word *slots = (const word *)table, *held_items = (const word *)items + 2;
  word *written = (word *)out, count = 0, end = slots[0] + slack;
  for (word at = 0; at < end; at++) {
    word held = slots[at + 2];
    if (held != 0) written[count++] = held_items[held - 1];
  }
  return count;
}

// Writes `length` bytes at `address` to a descriptor; the count written, or -1.
word strata_write(word descriptor, word address, word length) {
  if (descriptor == 1) return (word)fwrite((char *)address, 1, (size_t)length, stdout);
  fflush(stdout);
  return (word)write((int)descriptor, (char *)address, (size_t)length);
}

// Integers of `bits` bits, signed or not, held as the low bits of a word.
// An operation whose exact result is outside the type panics.
static wide exact(word value, word is_signed) { return is_signed ? (wide)value : (wide)(uint64_t)value; }

static word within(wide value, word bits, word is_signed) {
  wide low = is_signed ? -((wide)1 << (bits - 1)) : 0;
  wide high = is_signed ? ((wide)1 << (bits - 1)) - 1 : ((wide)1 << bits) - 1;
  if (value < low || value > high) fail("an integer operation overflows its type");
  return (word)value;
}

word strata_integer_add(word left, word right, word bits, word is_signed) { return within(exact(left, is_signed) + exact(right, is_signed), bits, is_signed); }
word strata_integer_sub(word left, word right, word bits, word is_signed) { return within(exact(left, is_signed) - exact(right, is_signed), bits, is_signed); }
word strata_integer_neg(word value, word bits, word is_signed) { return within(-exact(value, is_signed), bits, is_signed); }

// The product of two wide integers, or 1 when it does not fit one. (The compiler's own overflow check of this width calls a routine that clang's default libraries on Linux lack.)
static int wide_mul(wide left, wide right, wide *product) {
  unsigned __int128 a = left < 0 ? -(unsigned __int128)left : (unsigned __int128)left;
  unsigned __int128 b = right < 0 ? -(unsigned __int128)right : (unsigned __int128)right;
  int negative = (left < 0) != (right < 0);
  unsigned __int128 most = ((unsigned __int128)1 << 127) - (negative ? 0 : 1);
  if (b && a > most / b) return 1;
  unsigned __int128 size = a * b;
  *product = (wide)(negative ? -size : size);
  return 0;
}

word strata_integer_mul(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed), product;
  if (wide_mul(a, b, &product)) fail("an integer operation overflows its type");
  return within(product, bits, is_signed);
}

// Euclidean: the remainder is never negative.
word strata_integer_div(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed);
  if (b == 0) fail_division();
  wide quotient = a / b, remainder = a % b;
  if (remainder < 0) quotient += b > 0 ? -1 : 1;
  return within(quotient, bits, is_signed);
}

word strata_integer_rem(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed);
  if (b == 0) fail_division();
  wide remainder = a % b;
  if (remainder < 0) remainder += b > 0 ? b : -b;
  return within(remainder, bits, is_signed);
}

word strata_integer_pow(word base, word exponent, word bits, word is_signed) {
  if (exact(exponent, is_signed) < 0) fail("a negative exponent");
  wide result = 1, factor = exact(base, is_signed);
  uint64_t left = (uint64_t)exponent;
  while (left > 0) {
    if (left & 1) {
      if (wide_mul(result, factor, &result)) fail("an integer operation overflows its type");
      within(result, bits, is_signed);
    }
    left >>= 1;
    if (left > 0 && wide_mul(factor, factor, &factor)) fail("an integer operation overflows its type");
  }
  return within(result, bits, is_signed);
}

static word masked(word value, word bits, word is_signed) {
  if (bits >= 64) return value;
  uint64_t low = (uint64_t)value & (((uint64_t)1 << bits) - 1);
  if (is_signed && (low >> (bits - 1))) low |= ~(((uint64_t)1 << bits) - 1);
  return (word)low;
}

word strata_integer_and(word left, word right) { return left & right; }
word strata_integer_or(word left, word right) { return left | right; }
word strata_integer_xor(word left, word right) { return left ^ right; }

// Shifts never panic: bits shifted out are dropped.
word strata_integer_shl(word value, word count, word bits, word is_signed) {
  if (count < 0 || count >= bits) return 0;
  return masked((word)((uint64_t)value << count), bits, is_signed);
}

word strata_integer_shr(word value, word count, word bits, word is_signed) {
  if (count < 0 || count >= bits) return is_signed && value < 0 ? -1 : 0;
  return is_signed ? value >> count : (word)((uint64_t)value >> count);
}

word strata_integer_less(word left, word right, word is_signed) { return exact(left, is_signed) < exact(right, is_signed); }
word strata_integer_less_or_equal(word left, word right, word is_signed) { return exact(left, is_signed) <= exact(right, is_signed); }
word strata_equal_words(word left, word right) { return left == right; }

// Whether an integer of a type fits another type.
word strata_integer_fits(word value, word from_signed, word bits, word to_signed) {
  wide number = exact(value, from_signed);
  wide low = to_signed ? -((wide)1 << (bits - 1)) : 0;
  wide high = to_signed ? ((wide)1 << (bits - 1)) - 1 : ((wide)1 << bits) - 1;
  return number >= low && number <= high;
}

word strata_integer_text(word value, word is_signed) {
  char digits[32];
  int length = is_signed ? snprintf(digits, sizeof digits, "%lld", (long long)value) : snprintf(digits, sizeof digits, "%llu", (unsigned long long)value);
  return text_of(digits, (size_t)length);
}

// Texts.
word strata_text_address(word text) { return text + 16; }
word strata_text_length(word text) { return text_length(text); }
word strata_text_new(word length) { return new_text(length); }

word strata_text_equal(word left, word right) {
  return text_length(left) == text_length(right) && memcmp(text_bytes(left), text_bytes(right), (size_t)text_length(left)) == 0;
}

// -1, 0 or 1: the order of two texts by their bytes.
word strata_text_compare(word left, word right) {
  word a = text_length(left), b = text_length(right);
  int order = memcmp(text_bytes(left), text_bytes(right), (size_t)(a < b ? a : b));
  if (order != 0) return order < 0 ? -1 : 1;
  return a < b ? -1 : a > b ? 1 : 0;
}

// The offset of the first `part` in `text` at or after `from`, or -1.
word strata_text_find(word text, word part, word from) {
  word length = text_length(text), wanted = text_length(part);
  for (word at = from < 0 ? 0 : from; at + wanted <= length; at++) {
    if (memcmp(text_bytes(text) + at, text_bytes(part), (size_t)wanted) == 0) return at;
  }
  return -1;
}

// The outside world.

// What a task keeps between calls of the functions below is its own.
#define last_error (now()->outside->last_error)
#define run_output (now()->outside->run_output)
#define run_errors (now()->outside->run_errors)
#define run_arguments (now()->outside->run_arguments)
#define run_count (now()->outside->run_count)
#define run_room (now()->outside->run_room)
#define run_folder (now()->outside->run_folder)
#define folder_names (now()->outside->folder_names)
#define folder_count (now()->outside->folder_count)

static void keep(Kept *kept, const char *bytes, size_t size) {
  free(kept->bytes);
  kept->bytes = malloc(size ? size : 1);
  if (!kept->bytes) out_of_memory();
  memcpy(kept->bytes, bytes, size);
  kept->size = size;
}

// A text of what was kept, made where the running task allocates now.
static word kept_text(const Kept *kept) { return text_of(kept->bytes ? kept->bytes : "", kept->size); }

word strata_last_error(void) { return kept_text(&last_error); }

word strata_print_line(word text) {
  fwrite(text_bytes(text), 1, (size_t)text_length(text), stdout);
  fputc('\n', stdout);
  return 0;
}

static word note_error(const char *what, const char *path) {
  char message[1024];
  int length = snprintf(message, sizeof message, "%s: %s", path, what);
  keep(&last_error, message, (size_t)(length < (int)sizeof message ? length : (int)sizeof message - 1));
  return 0;
}

// `note_error` for a name this file made, which it frees.
static word named_error(const char *what, char *name) {
  note_error(what, name);
  free(name);
  return 0;
}

// The text of a file, or 0 with the reason in `strata_last_error`.
// A call that waits in the operating system runs on a helper thread while its
// task is parked (SPEC.md 9.13, `outside_call` in tasks.c): what it needs and
// what it gives are in a record of plain C values, since a helper has no task.
typedef struct {
  const char *name;
  char *bytes;
  size_t size;
  int failed;
} FileRead;

static void file_read_work(void *given) {
  FileRead *read_ = given;
  FILE *file = fopen(read_->name, "rb");
  if (!file) {
    read_->failed = 1;
    return;
  }
  // a file with a length is read in one piece; a pipe, to its end
  long length = fseek(file, 0, SEEK_END) == 0 ? ftell(file) : -1;
  if (length >= 0) fseek(file, 0, SEEK_SET);
  size_t room = length > 0 ? (size_t)length : 65536;
  read_->bytes = malloc(room + 1);
  for (;;) {
    size_t more = fread(read_->bytes + read_->size, 1, room - read_->size, file);
    read_->size += more;
    if (more == 0 || (length >= 0 && read_->size == (size_t)length)) break;
    if (read_->size == room) read_->bytes = realloc(read_->bytes, (room *= 2) + 1);
  }
  if (length >= 0 && read_->size != (size_t)length) read_->failed = 1;
  fclose(file);
}

word strata_read_file(word path) {
  char *name = c_string(path);
  FileRead read_ = {.name = name};
  outside_call(file_read_work, &read_);
  if (read_.failed) {
    free(read_.bytes);
    return named_error("cannot be read", name);
  }
  word text = text_of(read_.bytes, read_.size);
  free(read_.bytes);
  free(name);
  return text;
}

// 1, or 0 with the reason in `strata_last_error`.
typedef struct {
  const char *name, *bytes;
  size_t size;
  int failed;
} FileWrite;

static void file_write_work(void *given) {
  FileWrite *written = given;
  FILE *file = fopen(written->name, "wb");
  if (!file) {
    written->failed = 1;
    return;
  }
  size_t put = fwrite(written->bytes, 1, written->size, file);
  if (fclose(file) != 0 || put != written->size) written->failed = 1;
}

word strata_write_file(word path, word text) {
  char *name = c_string(path);
  FileWrite written = {.name = name, .bytes = text_bytes(text), .size = (size_t)text_length(text)};
  outside_call(file_write_work, &written);
  if (written.failed) return named_error("cannot be written", name);
  free(name);
  return 1;
}

word strata_argument_count(void) { return started_argc > 0 ? started_argc - 1 : 0; }
word strata_argument(word index) { return text_of(started_argv[index + 1], strlen(started_argv[index + 1])); }
// The number a test program is given as its first argument: the position of
// the test to run, or -1.
word strata_test_number(void) { return started_argc > 1 ? (word)atol(started_argv[1]) : -1; }

// A plain test's `Files` (SPEC.md 6.10): a new folder under $TMPDIR, which
// the program works in from then on, and which is removed with what it holds
// when the program ends through `exit`.
static char test_folder[1024];

static int test_folder_entry(const char *path, const struct stat *found, int kind, struct FTW *at) {
  (void)found;
  (void)kind;
  (void)at;
  return remove(path);
}

static void test_folder_remove(void) {
  if (chdir("/") == 0) nftw(test_folder, test_folder_entry, 16, FTW_DEPTH | FTW_PHYS);
}

word strata_test_folder(void) {
  if (test_folder[0]) return 0;
  const char *base = getenv("TMPDIR");
  if (!base || !*base) base = "/tmp";
  snprintf(test_folder, sizeof test_folder, "%s/strata-test-XXXXXX", base);
  if (!mkdtemp(test_folder) || chdir(test_folder) != 0) {
    fprintf(stderr, "panic: no temporary folder for the test's files: %s\n", test_folder);
    test_folder[0] = 0;
    leave_program(3);
  }
  atexit(test_folder_remove);
  return 0;
}

word strata_is_folder(word path) {
  struct stat found;
  char *name = c_string(path);
  int is = stat(name, &found) == 0 && S_ISDIR(found.st_mode);
  free(name);
  return is;
}


static int by_name(const void *left, const void *right) { return strcmp(*(char *const *)left, *(char *const *)right); }

// Reads a folder's entry names, sorted: how many, or -1 with the reason in `strata_last_error`.
word strata_list_folder(word path) {
  char *name = c_string(path);
  DIR *folder = opendir(name);
  if (!folder) {
    named_error("cannot be listed", name);
    return -1;
  }
  free(name);
  for (word at = 0; at < folder_count; at++) free(folder_names[at]);
  folder_count = 0;
  size_t room = 0;
  struct dirent *entry;
  while ((entry = readdir(folder))) {
    if (strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0) continue;
    if ((size_t)folder_count == room) {
      room = room ? room * 2 : 16;
      folder_names = realloc(folder_names, room * sizeof *folder_names);
    }
    folder_names[folder_count++] = strdup(entry->d_name);
  }
  closedir(folder);
  qsort(folder_names, (size_t)folder_count, sizeof *folder_names, by_name);
  return folder_count;
}

word strata_folder_entry(word index) { return text_of(folder_names[index], strlen(folder_names[index])); }

// Arithmetic that keeps the low bits of a result outside the type.
word strata_integer_wrapping_add(word left, word right, word bits, word is_signed) { return masked((word)((uint64_t)left + (uint64_t)right), bits, is_signed); }
word strata_integer_wrapping_sub(word left, word right, word bits, word is_signed) { return masked((word)((uint64_t)left - (uint64_t)right), bits, is_signed); }
word strata_integer_wrapping_mul(word left, word right, word bits, word is_signed) { return masked((word)((uint64_t)left * (uint64_t)right), bits, is_signed); }

word strata_integer_min(word left, word right, word is_signed) { return exact(left, is_signed) < exact(right, is_signed) ? left : right; }
word strata_integer_max(word left, word right, word is_signed) { return exact(left, is_signed) < exact(right, is_signed) ? right : left; }
word strata_integer_abs(word value, word bits, word is_signed) { return exact(value, is_signed) < 0 ? within(-exact(value, is_signed), bits, is_signed) : value; }

// Stops the program with the message of a code.
word strata_fail(word code) {
  fail(code == 1 ? "an index outside the list" : code == 2 ? "a byte offset outside the text" : code == 3 ? "a slice outside the text" : code == 4 ? "a key the dict does not have" : "a check failed");
  return 0;
}

// Hashes, never negative.
word strata_hash_mix(word hash, word value) {
  uint64_t mixed = ((uint64_t)hash ^ (uint64_t)value) * 0x9E3779B97F4A7C15ull;
  mixed ^= mixed >> 29;
  return (word)(mixed & 0x7FFFFFFFFFFFFFFFull);
}

// The program's identity, a hash of its LLVM text that the compiler writes
// beside it (`@strata_program_identity_value`); 0 for a program built by a
// compiler that writes none.
__attribute__((weak)) const word strata_program_identity_value = 0;

word strata_program_identity(void) { return strata_program_identity_value; }

word strata_text_hash(word text) {
  uint64_t hash = 1469598103934665603ull;
  for (word at = 0; at < text_length(text); at++) hash = (hash ^ (unsigned char)text_bytes(text)[at]) * 1099511628211ull;
  return (word)(hash & 0x7FFFFFFFFFFFFFFFull);
}

// Running a program: its name and arguments are given one by one, then it is
// run with a text as its standard input, and its output is read back.
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <time.h>
#include <sys/wait.h>

extern char **environ;

// The folder a program is started in: glibc has the call under its older name.
#if defined(__GLIBC__)
#define spawn_in_folder posix_spawn_file_actions_addchdir_np
#else
#define spawn_in_folder posix_spawn_file_actions_addchdir
#endif

// The folder the next program runs in; an empty text is the current one.
word strata_run_folder(word folder) {
  free(run_folder);
  run_folder = text_length(folder) > 0 ? c_string(folder) : NULL;
  return 0;
}

// The longest the next program may run, in milliseconds; 0 for no limit.
static long long run_limit;
word strata_run_limit(word milliseconds) {
  run_limit = milliseconds > 0 ? (long long)milliseconds : 0;
  return 0;
}

word strata_run_argument(word text) {
  if (run_count + 2 > run_room) {
    run_room = run_room ? run_room * 2 : 16;
    run_arguments = realloc(run_arguments, run_room * sizeof *run_arguments);
  }
  run_arguments[run_count++] = c_string(text);
  run_arguments[run_count] = NULL;
  return 0;
}

// What a descriptor's file holds, read from its start, and its size; the descriptor is closed.
static char *file_bytes(int descriptor, size_t *size) {
  off_t length = lseek(descriptor, 0, SEEK_END);
  lseek(descriptor, 0, SEEK_SET);
  char *bytes = malloc((size_t)(length > 0 ? length : 0) + 1);
  off_t got = 0;
  while (got < length) {
    ssize_t part = read(descriptor, bytes + got, (size_t)(length - got));
    if (part <= 0) break;
    got += part;
  }
  close(descriptor);
  *size = (size_t)got;
  return bytes;
}

static int scratch_file(void) {
  char name[] = "/tmp/strata-run-XXXXXX";
  int descriptor = mkstemp(name);
  if (descriptor >= 0) unlink(name);
  return descriptor;
}

// Runs the program whose name and arguments were given: its exit code, or
// with the reason in `strata_last_error`, -1 when it can't be started and -2
// when it was stopped at its time limit.
typedef struct {
  char **arguments;
  const char *folder, *input;
  size_t input_size, output_size, errors_size;
  char *output, *errors;
  int status;
  int failed;  // 1: no scratch file; 2: the program could not be started; 3: it ran past its limit and was stopped
  long long limit;  // milliseconds, 0 for none
} ProgramRun;

static long long run_clock(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (long long)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

// Waits for a child up to a limit, asking again after longer and longer naps: whether it ended in time. A child that did not is stopped.
static int waited_within(pid_t child, int *status, long long milliseconds) {
  long long end = run_clock() + milliseconds * 1000;
  long nap = 100;
  for (;;) {
    pid_t ended = waitpid(child, status, WNOHANG);
    if (ended == child) return 1;
    if (ended < 0 && errno != EINTR) return 1;
    if (run_clock() >= end) break;
    struct timespec rest = {0, nap * 1000};
    nanosleep(&rest, NULL);
    if (nap < 2000) nap *= 2;
  }
  kill(child, SIGKILL);
  waitpid(child, status, 0);
  return 0;
}

static void program_run_work(void *given) {
  ProgramRun *ran = given;
  int in = scratch_file(), out = scratch_file(), err = scratch_file();
  if (in < 0 || out < 0 || err < 0) {
    ran->failed = 1;
    return;
  }
  if (write(in, ran->input, ran->input_size) < 0) {}
  lseek(in, 0, SEEK_SET);
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, in, 0);
  posix_spawn_file_actions_adddup2(&actions, out, 1);
  posix_spawn_file_actions_adddup2(&actions, err, 2);
  if (ran->folder) spawn_in_folder(&actions, ran->folder);
  pid_t child;
  int failed = posix_spawnp(&child, ran->arguments[0], &actions, NULL, ran->arguments, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(in);
  if (failed) {
    ran->failed = 2;
    close(out);
    close(err);
    return;
  }
  if (ran->limit > 0) {
    if (!waited_within(child, &ran->status, ran->limit)) ran->failed = 3;
  } else {
    waitpid(child, &ran->status, 0);
  }
  ran->output = file_bytes(out, &ran->output_size);
  ran->errors = file_bytes(err, &ran->errors_size);
}

word strata_run(word input) {
  fflush(stdout);
  if (run_count == 0) {
    note_error("cannot be run", "a program");
    return -1;
  }
  ProgramRun ran = {.arguments = run_arguments, .folder = run_folder, .input = text_bytes(input), .input_size = (size_t)text_length(input), .limit = run_limit};
  run_limit = 0;
  outside_call(program_run_work, &ran);
  if (ran.failed == 3) {
    note_error("ran past its time limit", run_arguments[0]);
    free(ran.output);
    free(ran.errors);
  } else if (ran.failed) note_error("cannot be run", ran.failed == 1 ? "a program" : run_arguments[0]);
  for (size_t at = 0; at < run_count; at++) free(run_arguments[at]);
  run_count = 0;
  free(run_folder);
  run_folder = NULL;
  if (ran.failed) return ran.failed == 3 ? -2 : -1;
  keep(&run_output, ran.output, ran.output_size);
  keep(&run_errors, ran.errors, ran.errors_size);
  free(ran.output);
  free(ran.errors);
  return WIFEXITED(ran.status) ? WEXITSTATUS(ran.status) : 128 + WTERMSIG(ran.status);
}

word strata_run_output(void) { return kept_text(&run_output); }
word strata_run_errors(void) { return kept_text(&run_errors); }

word strata_print_error_line(word text) {
  fflush(stdout);
  fwrite(text_bytes(text), 1, (size_t)text_length(text), stderr);
  fputc('\n', stderr);
  return 0;
}

// The value of an environment variable, or 0 when it is not set.
word strata_environment(word name) {
  char *wanted = c_string(name);
  char *value = getenv(wanted);
  free(wanted);
  return value ? text_of(value, strlen(value)) : 0;
}

word strata_file_exists(word path) {
  struct stat found;
  char *name = c_string(path);
  int is = stat(name, &found) == 0;
  free(name);
  return is;
}

word strata_remove_file(word path) {
  char *name = c_string(path);
  if (remove(name) != 0) return named_error("cannot be removed", name);
  free(name);
  return 1;
}

// Renames a file over another, in one step.
word strata_rename_file(word from, word to) {
  char *old_name = c_string(from);
  char *new_name = c_string(to);
  int failed = rename(old_name, new_name) != 0;
  free(old_name);
  if (failed) return named_error("cannot be put in place", new_name);
  free(new_name);
  return 1;
}

// Makes a folder and the folders above it that are missing.
word strata_make_folder(word path) {
  char *name = c_string(path);
  for (char *at = name + 1; *at; at++) {
    if (*at == '/') {
      *at = 0;
      mkdir(name, 0777);
      *at = '/';
    }
  }
  struct stat found;
  if (mkdir(name, 0777) != 0 && !(stat(name, &found) == 0 && S_ISDIR(found.st_mode))) return named_error("cannot be made", name);
  free(name);
  return 1;
}

// `Int`: an integer of any size. A word with its low bit set holds the integer
// in its other 63 bits; any other is the address of a block: a header word,
// 1 when negative, the count of 32-bit limbs, and the limbs, least significant
// first, the last one not zero. An integer that fits the first form is always
// held so, so equal integers of that size are equal words.
typedef struct {
  int negative;
  size_t count;
  uint32_t *limbs;
} number;

#define SMALL_LIMIT ((wide)1 << 62)

static number number_of(word value, uint32_t scratch[2]) {
  number result;
  if (value & 1) {
    word small = value >> 1;
    uint64_t magnitude = small < 0 ? (uint64_t)(-small) : (uint64_t)small;
    result.negative = small < 0;
    scratch[0] = (uint32_t)magnitude;
    scratch[1] = (uint32_t)(magnitude >> 32);
    result.count = scratch[1] ? 2 : scratch[0] ? 1 : 0;
    result.limbs = scratch;
  } else {
    word *block = (word *)value;
    result.negative = (int)block[1];
    result.count = (size_t)block[2];
    result.limbs = (uint32_t *)(block + 3);
  }
  return result;
}

// The `Int` of a sign and limbs, which may end in zeros.
static word int_of(int negative, const uint32_t *limbs, size_t count) {
  while (count > 0 && limbs[count - 1] == 0) count--;
  if (count <= 2) {
    uint64_t magnitude = count > 0 ? limbs[0] : 0;
    if (count == 2) magnitude |= (uint64_t)limbs[1] << 32;
    if ((wide)magnitude < SMALL_LIMIT) {
      word small = negative ? -(word)magnitude : (word)magnitude;
      return (word)(((uint64_t)small << 1) | 1);
    }
  }
  word *block = (word *)strata_allocate(3 + (word)(count + 1) / 2);
  block[1] = negative;
  block[2] = (word)count;
  memcpy(block + 3, limbs, count * sizeof *limbs);
  return (word)block;
}

static word int_of_wide(wide value) {
  int negative = value < 0;
  unsigned __int128 magnitude = negative ? -(unsigned __int128)value : (unsigned __int128)value;
  uint32_t limbs[4] = {(uint32_t)magnitude, (uint32_t)(magnitude >> 32), (uint32_t)(magnitude >> 64), (uint32_t)(magnitude >> 96)};
  return int_of(negative, limbs, 4);
}

static int compare_magnitudes(number left, number right) {
  if (left.count != right.count) return left.count < right.count ? -1 : 1;
  for (size_t at = left.count; at-- > 0;) {
    if (left.limbs[at] != right.limbs[at]) return left.limbs[at] < right.limbs[at] ? -1 : 1;
  }
  return 0;
}

static int compare_numbers(number left, number right) {
  if (left.count == 0 && right.count == 0) return 0;
  if (left.negative != right.negative) return left.negative ? -1 : 1;
  int order = compare_magnitudes(left, right);
  return left.negative ? -order : order;
}

static uint32_t *scratch_limbs(size_t count) {
  uint32_t *limbs = calloc(count ? count : 1, sizeof *limbs);
  if (!limbs) fail("out of memory");
  return limbs;
}

// left + right when `subtract` is 0, else left - right.
static word add_numbers(number left, number right, int subtract) {
  int right_negative = subtract ? !right.negative : right.negative;
  size_t room = (left.count > right.count ? left.count : right.count) + 1;
  uint32_t *limbs = scratch_limbs(room);
  int negative;
  if (left.negative == right_negative) {
    uint64_t carry = 0;
    for (size_t at = 0; at < room; at++) {
      uint64_t sum = carry + (at < left.count ? left.limbs[at] : 0) + (at < right.count ? right.limbs[at] : 0);
      limbs[at] = (uint32_t)sum;
      carry = sum >> 32;
    }
    negative = left.negative;
  } else {
    int order = compare_magnitudes(left, right);
    number larger = order >= 0 ? left : right, smaller = order >= 0 ? right : left;
    int64_t borrow = 0;
    for (size_t at = 0; at < larger.count; at++) {
      int64_t difference = (int64_t)larger.limbs[at] - (at < smaller.count ? smaller.limbs[at] : 0) - borrow;
      borrow = difference < 0;
      limbs[at] = (uint32_t)(difference + (borrow ? ((int64_t)1 << 32) : 0));
    }
    negative = order >= 0 ? left.negative : right_negative;
  }
  word result = int_of(negative, limbs, room);
  free(limbs);
  return result;
}

static word multiply_numbers(number left, number right) {
  size_t room = left.count + right.count + 1;
  uint32_t *limbs = scratch_limbs(room);
  for (size_t i = 0; i < left.count; i++) {
    uint64_t carry = 0;
    for (size_t j = 0; j < right.count; j++) {
      uint64_t product = (uint64_t)left.limbs[i] * right.limbs[j] + limbs[i + j] + carry;
      limbs[i + j] = (uint32_t)product;
      carry = product >> 32;
    }
    limbs[i + right.count] += (uint32_t)carry;
  }
  word result = int_of(left.negative != right.negative, limbs, room);
  free(limbs);
  return result;
}

// The magnitudes' quotient and remainder, bit by bit. The divisor is not 0.
static void divide_magnitudes(number left, number right, uint32_t *quotient, uint32_t *remainder) {
  size_t room = right.count + 1;
  for (size_t bit = left.count * 32; bit-- > 0;) {
    uint32_t carry = (left.limbs[bit / 32] >> (bit % 32)) & 1;
    for (size_t at = 0; at < room; at++) {
      uint32_t next = remainder[at] >> 31;
      remainder[at] = (remainder[at] << 1) | carry;
      carry = next;
    }
    number current = {0, room, remainder};
    while (current.count > 0 && remainder[current.count - 1] == 0) current.count--;
    if (compare_magnitudes(current, right) >= 0) {
      int64_t borrow = 0;
      for (size_t at = 0; at < room; at++) {
        int64_t difference = (int64_t)remainder[at] - (at < right.count ? right.limbs[at] : 0) - borrow;
        borrow = difference < 0;
        remainder[at] = (uint32_t)(difference + (borrow ? ((int64_t)1 << 32) : 0));
      }
      quotient[bit / 32] |= (uint32_t)1 << (bit % 32);
    }
  }
}

// Euclidean division: left == right * quotient + remainder, 0 <= remainder < |right|.
static word divide_numbers(number left, number right, int want_remainder) {
  if (right.count == 0) fail_division();
  uint32_t *quotient = scratch_limbs(left.count + 2);
  uint32_t *remainder = scratch_limbs(right.count + 2);
  divide_magnitudes(left, right, quotient, remainder);
  number rest = {0, right.count + 1, remainder};
  while (rest.count > 0 && remainder[rest.count - 1] == 0) rest.count--;
  word result;
  if (left.negative && rest.count > 0) {
    // one more step down, so that the remainder is not negative
    if (want_remainder) {
      result = add_numbers((number){0, right.count, right.limbs}, rest, 1);
    } else {
      uint32_t one = 1;
      number whole = {0, left.count + 1, quotient};
      while (whole.count > 0 && quotient[whole.count - 1] == 0) whole.count--;
      word bumped = add_numbers(whole, (number){0, 1, &one}, 0);
      uint32_t scratch[2];
      number magnitude = number_of(bumped, scratch);
      result = int_of(!right.negative, magnitude.limbs, magnitude.count);
      strata_drop(bumped);
    }
  } else if (want_remainder) {
    result = int_of(0, remainder, right.count + 1);
  } else {
    result = int_of(left.negative != right.negative, quotient, left.count + 1);
  }
  free(quotient);
  free(remainder);
  return result;
}

// An `Int` from a machine integer's word.
word strata_int_from_word(word value, word is_signed) { return int_of_wide(exact(value, is_signed)); }

// Whether an `Int` fits a machine integer type.
word strata_int_fits(word value, word bits, word is_signed) {
  if (value & 1) {
    wide number_value = value >> 1;
    wide low = is_signed ? -((wide)1 << (bits - 1)) : 0;
    wide high = is_signed ? ((wide)1 << (bits - 1)) - 1 : ((wide)1 << bits) - 1;
    return number_value >= low && number_value <= high;
  }
  uint32_t scratch[2];
  number big = number_of(value, scratch);
  if (big.count > 2 || bits < 64) return 0;
  uint64_t magnitude = big.limbs[0] | ((uint64_t)big.limbs[1] << 32);
  if (is_signed) return big.negative ? magnitude <= ((uint64_t)1 << 63) : magnitude < ((uint64_t)1 << 63);
  return !big.negative;
}

// The word of an `Int` that fits 64 bits; a panic otherwise.
word strata_int_word(word value) {
  if (value & 1) return value >> 1;
  uint32_t scratch[2];
  number big = number_of(value, scratch);
  if (big.count > 2) fail("an integer does not fit 64 bits");
  uint64_t magnitude = big.limbs[0] | ((uint64_t)big.limbs[1] << 32);
  return big.negative ? -(word)magnitude : (word)magnitude;
}

word strata_int_add(word left, word right) {
  if (left & right & 1) return int_of_wide((wide)(left >> 1) + (right >> 1));
  uint32_t a[2], b[2];
  return add_numbers(number_of(left, a), number_of(right, b), 0);
}

word strata_int_sub(word left, word right) {
  if (left & right & 1) return int_of_wide((wide)(left >> 1) - (right >> 1));
  uint32_t a[2], b[2];
  return add_numbers(number_of(left, a), number_of(right, b), 1);
}

word strata_int_mul(word left, word right) {
  if (left & right & 1) return int_of_wide((wide)(left >> 1) * (right >> 1));
  uint32_t a[2], b[2];
  return multiply_numbers(number_of(left, a), number_of(right, b));
}

// Two small numbers divided as `divide_numbers` divides: the remainder is
// never negative.
static int small_division(word left, word right, word *quotient, word *remainder) {
  if (!(left & right & 1) || (right >> 1) == 0) return 0;
  word a = left >> 1, b = right >> 1;
  word q = a / b, r = a % b;
  if (r < 0) {
    if (b > 0) { q -= 1; r += b; } else { q += 1; r -= b; }
  }
  *quotient = q;
  *remainder = r;
  return 1;
}

word strata_int_div(word left, word right) {
  word q, r;
  if (small_division(left, right, &q, &r)) return int_of_wide((wide)q);
  uint32_t a[2], b[2];
  return divide_numbers(number_of(left, a), number_of(right, b), 0);
}

word strata_int_rem(word left, word right) {
  word q, r;
  if (small_division(left, right, &q, &r)) return int_of_wide((wide)r);
  uint32_t a[2], b[2];
  return divide_numbers(number_of(left, a), number_of(right, b), 1);
}

word strata_int_neg(word value) {
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  return int_of(!given.negative, given.limbs, given.count);
}

word strata_int_abs(word value) {
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  return int_of(0, given.limbs, given.count);
}

word strata_int_pow(word base, word exponent) {
  if (!(exponent & 1) || (exponent >> 1) < 0) fail("an exponent that is negative or too large");
  word result = 3, factor = held(base);
  for (word left = exponent >> 1; left > 0; left >>= 1) {
    if (left & 1) {
      word product = strata_int_mul(result, factor);
      strata_drop(result);
      result = product;
    }
    if (left > 1) {
      word square = strata_int_mul(factor, factor);
      strata_drop(factor);
      factor = square;
    }
  }
  strata_drop(factor);
  return result;
}

static int compare_ints(word left, word right) {
  if (left & right & 1) return left < right ? -1 : left > right;
  uint32_t a[2], b[2];
  return compare_numbers(number_of(left, a), number_of(right, b));
}

word strata_int_less(word left, word right) { return compare_ints(left, right) < 0; }
word strata_int_less_or_equal(word left, word right) { return compare_ints(left, right) <= 0; }
word strata_int_equal(word left, word right) { return compare_ints(left, right) == 0; }
// -1, 0 or 1: the order of two integers, and of two plain words.
word strata_int_order(word left, word right) { int order = compare_ints(left, right); return order < 0 ? -1 : order > 0 ? 1 : 0; }
word strata_word_order(word left, word right) { return left < right ? -1 : left > right ? 1 : 0; }
word strata_int_min(word left, word right) { return held(compare_ints(left, right) <= 0 ? left : right); }
word strata_int_max(word left, word right) { return held(compare_ints(left, right) >= 0 ? left : right); }

// A number in two's complement, in `room` limbs: room is more than its count,
// so the top limb holds the sign alone.
static void complement_of(number given, uint32_t *limbs, size_t room) {
  uint64_t carry = 1;
  for (size_t at = 0; at < room; at++) {
    uint32_t limb = at < given.count ? given.limbs[at] : 0;
    if (given.negative) {
      uint64_t sum = (uint64_t)(uint32_t)~limb + carry;
      limbs[at] = (uint32_t)sum;
      carry = sum >> 32;
    } else {
      limbs[at] = limb;
    }
  }
}

// Bit operations read an integer of any size in two's complement, a negative
// one with ones without end above it. `operation` is '&', '|' or '^'.
static word bits_of_ints(word left, word right, char operation) {
  if (left & right & 1) {
    word a = left >> 1, b = right >> 1;
    return int_of_wide((wide)(operation == '&' ? a & b : operation == '|' ? a | b : a ^ b));
  }
  uint32_t first[2], second[2];
  number a = number_of(left, first), b = number_of(right, second);
  size_t room = (a.count > b.count ? a.count : b.count) + 1;
  uint32_t *x = scratch_limbs(room), *y = scratch_limbs(room);
  complement_of(a, x, room);
  complement_of(b, y, room);
  for (size_t at = 0; at < room; at++) x[at] = operation == '&' ? x[at] & y[at] : operation == '|' ? x[at] | y[at] : x[at] ^ y[at];
  int negative = (x[room - 1] >> 31) != 0;
  if (negative) {
    uint64_t carry = 1;
    for (size_t at = 0; at < room; at++) {
      uint64_t sum = (uint64_t)(uint32_t)~x[at] + carry;
      x[at] = (uint32_t)sum;
      carry = sum >> 32;
    }
  }
  word result = int_of(negative, x, room);
  free(x);
  free(y);
  return result;
}

word strata_int_and(word left, word right) { return bits_of_ints(left, right, '&'); }
word strata_int_or(word left, word right) { return bits_of_ints(left, right, '|'); }
word strata_int_xor(word left, word right) { return bits_of_ints(left, right, '^'); }

// The low 64 bits of an integer of any size, in two's complement.
word strata_int_low_word(word value) {
  if (value & 1) return value >> 1;
  uint32_t scratch[2], limbs[3];
  complement_of(number_of(value, scratch), limbs, 3);
  return (word)(limbs[0] | ((uint64_t)limbs[1] << 32));
}

// value * 2^count; a count below 0 gives 0, as a shift past the end does.
word strata_int_shl(word value, word count) {
  word places = strata_int_word(count);
  if (places < 0) return 1;
  if ((value & 1) && places < 60) return int_of_wide((wide)(value >> 1) << places);
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  size_t whole = (size_t)places / 32, part = (size_t)places % 32, room = given.count + whole + 1;
  uint32_t *limbs = scratch_limbs(room);
  for (size_t at = 0; at < given.count; at++) {
    uint64_t moved = (uint64_t)given.limbs[at] << part;
    limbs[at + whole] |= (uint32_t)moved;
    limbs[at + whole + 1] |= (uint32_t)(moved >> 32);
  }
  word result = int_of(given.negative, limbs, room);
  free(limbs);
  return result;
}

// value / 2^count, rounded down, as a shift of a negative number in two's
// complement does.
word strata_int_shr(word value, word count) {
  word places = strata_int_word(count);
  if (places <= 0) return held(value);
  if (value & 1) {
    if (places >= 63) return int_of_wide((value >> 1) < 0 ? -1 : 0);
    return int_of_wide((wide)((value >> 1) >> places));
  }
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  size_t whole = (size_t)places / 32, part = (size_t)places % 32;
  if (whole >= given.count) return int_of_wide(given.negative ? -1 : 0);
  size_t room = given.count - whole + 1;
  uint32_t *limbs = scratch_limbs(room);
  int dropped = 0;
  for (size_t at = 0; at < whole; at++) dropped |= given.limbs[at] != 0;
  if (part && (given.limbs[whole] & (((uint32_t)1 << part) - 1))) dropped = 1;
  for (size_t at = whole; at < given.count; at++) {
    uint64_t pair = given.limbs[at] | (at + 1 < given.count ? (uint64_t)given.limbs[at + 1] << 32 : 0);
    limbs[at - whole] = (uint32_t)(pair >> part);
  }
  if (given.negative && dropped) {
    // rounding down: one more away from 0
    uint64_t carry = 1;
    for (size_t at = 0; at < room && carry; at++) {
      uint64_t sum = (uint64_t)limbs[at] + carry;
      limbs[at] = (uint32_t)sum;
      carry = sum >> 32;
    }
  }
  word result = int_of(given.negative, limbs, room);
  free(limbs);
  return result;
}

word strata_int_text(word value) {
  if (value & 1) {
    char digits[32];
    int length = snprintf(digits, sizeof digits, "%lld", (long long)(value >> 1));
    return text_of(digits, (size_t)length);
  }
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  size_t room = given.count * 10 + 2;
  char *digits = malloc(room);
  size_t at = room;
  uint32_t *left = scratch_limbs(given.count);
  memcpy(left, given.limbs, given.count * sizeof *left);
  size_t count = given.count;
  while (count > 0) {
    uint64_t rest = 0;
    for (size_t limb = count; limb-- > 0;) {
      uint64_t current = (rest << 32) | left[limb];
      left[limb] = (uint32_t)(current / 10);
      rest = current % 10;
    }
    digits[--at] = (char)('0' + rest);
    while (count > 0 && left[count - 1] == 0) count--;
  }
  if (given.negative) digits[--at] = '-';
  word text = text_of(digits + at, room - at);
  free(digits);
  free(left);
  return text;
}

// The `Int` a decimal text writes, with `-` before a negative one.
word strata_int_parse(word text) {
  word result = 1, ten = 21;
  int negative = 0;
  for (word at = 0; at < text_length(text); at++) {
    char byte = text_bytes(text)[at];
    if (byte == '-') {
      negative = 1;
      continue;
    }
    word product = strata_int_mul(result, ten);
    word sum = strata_int_add(product, (word)(((uint64_t)(byte - '0') << 1) | 1));
    strata_drop(result);
    strata_drop(product);
    result = sum;
  }
  if (!negative) return result;
  word negated = strata_int_neg(result);
  strata_drop(result);
  return negated;
}

// The number of bits of an integer's magnitude: 0 for 0.
word strata_int_bit_length(word value) {
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  if (given.count == 0) return 0;
  uint32_t top = given.limbs[given.count - 1];
  word bits = 0;
  while (top) { bits++; top >>= 1; }
  return (word)(given.count - 1) * 32 + bits;
}

// Floats (SPEC.md 7.3). A float of any format is held as the bits of the
// double with its value. An operation computes in double and rounds the
// result to its format: for + - * / and sqrt that is the format's own
// rounding, a double having more than twice the bits of the others. A result
// that is not finite stops the program; -0.0 is given as 0.0. The formats:
// 64, 32, 16, and 17 for bf16, which rounds to f32 first.
#include <math.h>

static double float_of(word bits) { double value; memcpy(&value, &bits, sizeof value); return value; }

static word word_of_float(double value) {
  if (value == 0) value = 0.0;
  word bits;
  memcpy(&bits, &value, sizeof bits);
  return bits;
}

static double rounded_to(double value, word format) {
  if (format == 64) return value;
  if (format == 16) return (double)(_Float16)value;
  float narrow = (float)value;
  if (format == 32 || !isfinite(narrow)) return (double)narrow;
  // bf16: the top 16 bits of the f32, the rest rounded to nearest, ties to even
  uint32_t pattern;
  memcpy(&pattern, &narrow, sizeof pattern);
  pattern += 0x7FFF + ((pattern >> 16) & 1);
  pattern &= 0xFFFF0000u;
  memcpy(&narrow, &pattern, sizeof narrow);
  return (double)narrow;
}

static word finite(double value, word format) {
  double rounded = rounded_to(value, format);
  if (!isfinite(rounded)) fail("a float operation's result is not finite");
  return word_of_float(rounded);
}

word strata_float_add(word left, word right, word format) { return finite(float_of(left) + float_of(right), format); }
word strata_float_sub(word left, word right, word format) { return finite(float_of(left) - float_of(right), format); }
word strata_float_mul(word left, word right, word format) { return finite(float_of(left) * float_of(right), format); }
word strata_float_div(word left, word right, word format) { return finite(float_of(left) / float_of(right), format); }
word strata_float_neg(word value) { return word_of_float(-float_of(value)); }
word strata_float_less(word left, word right) { return float_of(left) < float_of(right); }
word strata_float_less_or_equal(word left, word right) { return float_of(left) <= float_of(right); }

// A float rounded to another format: its bits, or -1 for one past the
// format's range (no finite double has those bits).
word strata_float_round(word value, word format) {
  double rounded = rounded_to(float_of(value), format);
  return isfinite(rounded) ? word_of_float(rounded) : -1;
}

// A float is mantissa * 2^exponent, the mantissa an integer below 2^53.
word strata_float_mantissa(word value) {
  int exponent;
  return (word)ldexp(frexp(float_of(value), &exponent), 53);
}

word strata_float_exponent(word value) {
  int exponent;
  frexp(float_of(value), &exponent);
  return (word)exponent - 53;
}

// mantissa * 2^exponent for a mantissa below 2^53 whose product is a double.
word strata_float_scaled(word mantissa, word exponent) { return word_of_float(ldexp((double)mantissa, (int)exponent)); }

// The math functions, by number: 0 sqrt, 1 exp, 2 ln, 3 sin, 4 cos, 5 tan,
// 6 atan, 7 floor, 8 ceiling, 9 log2, 10 log10, 11 asin, 12 acos.
word strata_float_math(word function, word value, word format) {
  double x = float_of(value), result;
  switch (function) {
    case 0: result = sqrt(x); break;
    case 1: result = exp(x); break;
    case 2: result = log(x); break;
    case 3: result = sin(x); break;
    case 4: result = cos(x); break;
    case 5: result = tan(x); break;
    case 6: result = atan(x); break;
    case 7: result = floor(x); break;
    case 8: result = ceil(x); break;
    case 9: result = log2(x); break;
    case 10: result = log10(x); break;
    case 11: result = asin(x); break;
    default: result = acos(x); break;
  }
  return finite(result, format);
}

word strata_float_power(word base, word exponent, word format) { return finite(pow(float_of(base), float_of(exponent)), format); }
word strata_float_atan2(word y, word x, word format) { return finite(atan2(float_of(y), float_of(x)), format); }

word strata_int_hash(word value) {
  if (value & 1) return strata_hash_mix(17, value >> 1);
  uint32_t scratch[2];
  number given = number_of(value, scratch);
  word hash = given.negative ? 19 : 23;
  for (size_t at = 0; at < given.count; at++) hash = strata_hash_mix(hash, given.limbs[at]);
  return hash;
}

// The offset of the first byte of a text that is not UTF-8, or -1: a cut
// sequence, an overlong form, a surrogate, a code point past U+10FFFF.
word strata_utf8_fault(word text) {
  const unsigned char *bytes = (const unsigned char *)text_bytes(text);
  word length = text_length(text);
  for (word at = 0; at < length;) {
    unsigned char lead = bytes[at];
    word more = lead < 0x80 ? 0 : (lead & 0xE0) == 0xC0 ? 1 : (lead & 0xF0) == 0xE0 ? 2 : (lead & 0xF8) == 0xF0 ? 3 : -1;
    if (more < 0 || at + more >= length + (more == 0)) return at;
    uint32_t point = more == 0 ? lead : more == 1 ? lead & 0x1F : more == 2 ? lead & 0x0F : lead & 0x07;
    for (word next = 1; next <= more; next++) {
      if ((bytes[at + next] & 0xC0) != 0x80) return at;
      point = (point << 6) | (bytes[at + next] & 0x3F);
    }
    if ((more == 1 && point < 0x80) || (more == 2 && point < 0x800) || (more == 3 && point < 0x10000)) return at;
    if (point > 0x10FFFF || (point >= 0xD800 && point <= 0xDFFF)) return at;
    at += more + 1;
  }
  return -1;
}

// The next line of standard input without its end, or 0 at the end.
typedef struct {
  char *line;
  ssize_t length;
} LineRead;

static void line_read_work(void *given) {
  LineRead *read_ = given;
  size_t room = 0;
  read_->length = getline(&read_->line, &room, stdin);
}

word strata_read_line(void) {
  LineRead read_ = {0};
  outside_call(line_read_work, &read_);
  if (read_.length < 0) {
    free(read_.line);
    return 0;
  }
  if (read_.length > 0 && read_.line[read_.length - 1] == '\n') read_.length--;
  word text = text_of(read_.line, (size_t)read_.length);
  free(read_.line);
  return text;
}

#undef last_error
#undef run_output
#undef run_errors
#undef run_arguments
#undef run_count
#undef run_room
#undef run_folder
#undef folder_names
#undef folder_count

#include "tasks.c"
