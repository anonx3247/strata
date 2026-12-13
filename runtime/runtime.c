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

// core.pages, the page allocator in Strata: the backend gives these routines
// their C names. The running task's heap is the thread's slot of the key
// `strata_heap_key`, which the runtime sets wherever the running heap changes
// and the program reads inline (a thread's slots start at the register
// tpidrro_el0, the slot of key k at word k).
word strata_allocate(word words);
word strata_allocate_in(word heap, word words);
word strata_free(word block);
word strata_free_in(word heap, word block);
word strata_pages_start(word flags);
word strata_heap_start(word near, word outer);
word strata_heap_end(word heap);
word strata_heap_adopt(word taker, word giver);
word strata_heap_limit(word heap, word words);
__attribute__((weak_import)) word strata_staging_start(word arena, word outer);
__attribute__((weak_import)) word strata_block_heap(word block);
__attribute__((weak_import)) word strata_placed_freed(word arena);
#define HEAP_DESTINATION 63
#include <pthread.h>
word strata_heap_key;
#define strata_heap ((word)pthread_getspecific((pthread_key_t)strata_heap_key))
// core.pages' region word holding `strata_heap_key`, for core.memory to switch the running heap to a `Mutex`'s
#define REGION_HEAP_KEY 7
#define strata_heap_set(value) pthread_setspecific((pthread_key_t)strata_heap_key, (void *)(word)(value))

// A heap's tallies, words of core.pages' heap at its offsets HEAP_LIVE_BLOCKS ..
// HEAP_PAGE_WORDS: blocks and words live, blocks allocated, the most words live at once, words of pages held.
#define TALLY(heap, offset) (((word *)(heap)->pages)[offset])
#define LIVE_BLOCKS 3
#define LIVE_WORDS 4
#define ALLOCATED 5
#define PEAK_WORDS 6
#define PAGE_WORDS_HELD 7
// core.pages' flag of the region: a freed block is poisoned and kept
#define POISON_FREED 1
#define TALLIED 2

// A task's memory (SPEC.md 9.12, 10.1): a heap of core.pages (`pages`). An
// arena (10.3) is a heap inside its task's, `outer`.
typedef struct Heap {
  word pages;
  struct Heap *outer;
  word depth;
  put_aside *aside;
  size_t aside_count, aside_room, release_depth;
  int releasing_aside;
} Heap;

// Bytes the runtime keeps between calls for a task: no block, so no heap (an arena's least of all) holds them.
// `bytes` is laid out as a text is (its length at word 1, its bytes from byte 16), so that core copies it into a text it allocates.
typedef struct {
  char *bytes;
  size_t size;
} Kept;

typedef struct {
  Kept last_error, run_output, run_errors, answer;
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
  word copy_outer;  // the heap an arena's value is copied out to, while it is: a counted block of it is held once more, not copied
  word copy_placed;  // the heap an arena placed its value's blocks in, while the value is copied out: those blocks stay where they are
  word copy_answer;
  int copy_frozen;
  word arc_sealing;  // the `arc` heap a value is sealed for in place (core.memory's `arc_sealed`), 0 otherwise
  int copy_thaw;  // the copy under way takes a frozen region's blocks too: the value leaves its `frozen` block
  int sharing;
  struct Scope *share_scope;
  // a survey of a value by its copy routine (`heap_is_value`, tasks.c): it copies nothing
  int surveying, survey_failed;
  void *leaving;  // with `freezing` 2, the `frozen` region a value leaves (`strata_frozen_copy`, tasks.c)
  int freezing;  // the survey checks (1) a value may be frozen in place (`strata_freeze`, tasks.c): `survey_reached` holds triples of a block, its count and its holders within the value; (2) a value leaving a `frozen` block may leave with no copy
  size_t survey_blocks, survey_words;
  word *survey_reached;  // the blocks the survey went into, marked `SURVEYED` until it ends
  size_t survey_reached_room;
  // a copy of a value that is all its heap holds into fresh pages (`heap_compacted`, tasks.c), which surveys it as it
  // goes: each block it went into is marked `SURVEYED`, its count word the address of its copy, and its count kept
  // in `survey_reached` beside it, to put back when the copy is given up
  struct Handed *compact_to;
  word compact_pages;  // the heap of core.pages the copy goes into
  word survey_last;  // the block the survey went into last
  word *survey_owned;  // pairs of a block and its word 1, to put back
  size_t survey_owned_count, survey_owned_room;
  word *survey_shared;  // the blocks shared by a scope the value holds, once for each word that holds one
  size_t survey_shared_count, survey_shared_room;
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

// A heap of its own for a task (`outer` NULL) or an arena inside `outer`.
static void heap_start(Heap *heap, Heap *outer) {
  memset(heap, 0, sizeof *heap);
  heap->outer = outer;
  heap->depth = outer ? outer->depth + 1 : 0;
  heap->pages = strata_heap_start(strata_heap, outer ? outer->pages : 0);
}

void strata_start(int argc, char **argv) {
  started_argc = argc;
  started_argv = argv;
  stack_t alternate = {.ss_sp = fault_stack, .ss_size = sizeof fault_stack, .ss_flags = 0};
  sigaltstack(&alternate, NULL);
  if (getenv("STRATA_POISON")) poisoning = 1;
  if (getenv("STRATA_LEAKS")) listing_leaks = 1;
  int tallied = getenv("STRATA_MEMORY") || listing_leaks || getenv("STRATA_COUNTS");
  pthread_key_t heap_key;
  if (pthread_key_create(&heap_key, NULL) != 0) {
    fputs("panic: no thread key for the running heap\n", stderr);
    _exit(3);
  }
  strata_heap_key = (word)heap_key;
  main_heap.pages = strata_pages_start((poisoning ? POISON_FREED : 0) | (tallied ? TALLIED : 0));
  strata_heap_set(main_heap.pages);
  ((word *)*(word *)main_heap.pages)[REGION_HEAP_KEY] = strata_heap_key;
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

// The site a call noted (a build for fuzzing notes one), shown when a check
// of the routine it entered fails.
static word noted_site;
word strata_site_show(word site);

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

// Memory (SPEC.md 10.1): every block is counted. A block is one header word, then its words; a value is the address
// of the first of those. The header's low half holds the size in words (bits 0 to 15; SIZE_ESCAPE says the size is
// the word before the header, for blocks of SIZE_ESCAPE words or more), the depth (bits 16 to 23) and the marks;
// its high half is the count of the places that hold the block, a signed 32-bit word (`COUNT_OF`).
// Compiled code adds to a count where a place takes a value (`strata_dup`) and
// takes from it where a place lets one go; the block is freed when its count
// reaches 0. One task counts a block, so a count is a plain word. A count of
// -1 is a block that is never counted: the program's own texts, and the blocks
// of a frozen value (10.4).
// Each task has a heap of its own (9.12): pages of core.pages, whose blocks
// go back to the page they came from. The mark `depth` of a block is how many
// arenas were open in its task when it was made.
// STRATA_MEMORY=1 says, when the program ends, how many blocks were never
// freed;
// STRATA_POISON=1 fills each freed block with a word that is no value, never
// uses it again, and stops the program when a count of it is touched.
#define COUNT_OF(value) (((int32_t *)(value))[-1])
#define HEADER_OF(value) (((uint32_t *)(value))[-2])
#define IMMORTAL (-1)
#define FREED (-2)
// The counts of blocks a scope shares with its tasks (10.5) are SHARED and below, one for each scope: the tasks
// read such a block and count nothing; the scope's own task counts it in the scope's table (tasks.c).
#define SHARED (-3)
#define IS_SHARED(count) ((count) <= SHARED && (count) > CELL)
// The count of an `Atomic`'s or a `Mutex`'s cell (SPEC.md 10.8; core.memory's `CELL_COUNT`): its holders are
// counted at its word CELL_HOLDERS with atomic adds, by any thread, and it is never copied. Cells are allocated in
// the region's cell heap (core.pages), which outlives every task; the region's word REGION_CELLS_LIVE counts them.
#define CELL (-1073741824)
#define CELL_HOLDERS 2
// The counts of an atomically counted block (core.allocator's `arc`, SPEC.md 10.5) are below CELL: ARC_ZERO and the
// holders, changed with atomic adds by any thread. Such a block reaches only blocks of its kind, static ones and cells.
#define ARC_ZERO INT32_MIN
#define IS_ARC(count) ((count) < CELL)
// core.pages' HEAP_HOLDS_ARC: a heap holding an atomically counted block gives its pages to an `arc` heap when it ends.
#define HEAP_HOLDS_ARC 68
#define REGION_CELLS_LIVE 6
#define POISON ((word)0xDEADBEEFDEADBEE0ull)
#define BLOCK_LIMIT ((uint64_t)1 << 20)
#define SIZE_FIELD 0xFFFFu
// The size field of a block whose size is the word before its header.
#define SIZE_ESCAPE 0xFFFFu
// The size field of a block a compacting copy went into: the header word is its copy's address over 8, shifted by 16.
#define FORWARDED 0xFFFEu
#define SIZE_OF(value) ((HEADER_OF(value) & SIZE_FIELD) == SIZE_ESCAPE ? (size_t)((uint64_t)((word *)(value))[-2] >> 16) : (size_t)(HEADER_OF(value) & SIZE_FIELD))
#define HEADER_WORDS_OF(value) ((HEADER_OF(value) & SIZE_FIELD) == SIZE_ESCAPE ? 2 : 1)
#define DEPTH_SHIFT 16
// A block of an arena that a second place took (10.3): never changed where it is again. Set by a dup of the block.
#define HELD_TWICE (1u << 24)
// A block an arena placed where its value goes (core.pages' PLACED_BIT): never counted until the arena's end counts it.
#define PLACED (1u << 25)
// A block of a frozen region (its count is IMMORTAL, as a static block's is).
#define FROZEN (1u << 26)
// A block a survey went into (`heap_is_value`, tasks.c), marked only while the survey runs.
#define SURVEYED (1u << 27)
// Bit 28 is kept for blocks freed through an allocator's own free.
#define DEPTH_OF(header) (((header) >> DEPTH_SHIFT) & 0xFF)

#include <pthread.h>

// What the heaps that ended had, added up under `totals_lock`.
static pthread_mutex_t totals_lock = PTHREAD_MUTEX_INITIALIZER;
static size_t ended_live_blocks, ended_live_words, ended_allocated, ended_peak_words, ended_heap_words;
word strata_drop(word value);

static void report_memory(void) {
  Heap *heap = &main_heap;
  size_t cells = (size_t)__atomic_load_n(&((word *)*(word *)heap->pages)[REGION_CELLS_LIVE], __ATOMIC_SEQ_CST);
  size_t live_blocks = (size_t)TALLY(heap, LIVE_BLOCKS) + ended_live_blocks + cells, live_words = (size_t)TALLY(heap, LIVE_WORDS) + ended_live_words;
  size_t peak_words = (size_t)TALLY(heap, PEAK_WORDS) > ended_peak_words ? (size_t)TALLY(heap, PEAK_WORDS) : ended_peak_words;
  fprintf(stderr, "memory: %zu blocks live at the end%s (%zu KB), %zu allocated, peak %zu MB in blocks, %zu MB of pages\n", live_blocks, ended_early ? ", which an exit inside the program reached" : "", live_words >> 7, (size_t)TALLY(heap, ALLOCATED) + ended_allocated, peak_words >> 17, ((size_t)TALLY(heap, PAGE_WORDS_HELD) + ended_heap_words) >> 17);
}

// The count operations a program ran, when its LLVM text was built to count
// them (tools/count-operations.sh): said with STRATA_COUNTS=1 beside the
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
  fprintf(stderr, "counts: %lld dups and %lld drops of blocks, %zu blocks allocated\n", (long long)strata_counted_dups, (long long)strata_counted_drops, (size_t)TALLY(&main_heap, ALLOCATED) + ended_allocated);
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

// Gives back everything a heap has: its task ended, or its arena did. What is
// still live in a heap that ended as its code wrote (`clean`) was never
// freed: it is counted with the blocks live at the program's end.
static void heap_end(Heap *heap, int clean) {
  pthread_mutex_lock(&totals_lock);
  if (clean) {
    ended_live_blocks += (size_t)TALLY(heap, LIVE_BLOCKS);
    ended_live_words += (size_t)TALLY(heap, LIVE_WORDS);
  }
  ended_allocated += (size_t)TALLY(heap, ALLOCATED);
  ended_heap_words += (size_t)TALLY(heap, PAGE_WORDS_HELD);
  if ((size_t)TALLY(heap, PEAK_WORDS) > ended_peak_words) ended_peak_words = (size_t)TALLY(heap, PEAK_WORDS);
  pthread_mutex_unlock(&totals_lock);
  free(heap->aside);
  heap->aside = NULL;
  // poisoned blocks stay where they are, to be found if they are used
  if (!poisoning) strata_heap_end(heap->pages);
  heap->pages = 0;
}

// One more place holds a value. A word that is no block's address is left alone.
void strata_dup(word value) {
  if (!is_block(value)) return;
  int32_t *count = &COUNT_OF(value);
  if (*count > 0) ++*count;
  else if (*count == CELL) __atomic_add_fetch(&((word *)value)[CELL_HOLDERS], 1, __ATOMIC_SEQ_CST);
  else if (IS_ARC(*count)) __atomic_add_fetch(count, 1, __ATOMIC_RELAXED);
  else if (IS_SHARED(*count)) shared_count(value, 1);
  else if (*count != IMMORTAL) freed_block_used(value);
  else if (DEPTH_OF(HEADER_OF(value)) != 0 || (HEADER_OF(value) & PLACED)) HEADER_OF(value) |= HELD_TWICE;
}

// One place fewer holds a value: 1 when none is left, and the caller lets go of what the block holds and frees it.
word strata_release(word value) {
  if (!is_block(value)) return 0;
  int32_t *count = &COUNT_OF(value);
  if (*count > 1) {
    --*count;
    return 0;
  }
  if (*count == 1) return 1;
  if (*count == CELL) {
    if (__atomic_sub_fetch(&((word *)value)[CELL_HOLDERS], 1, __ATOMIC_SEQ_CST) != 0) return 0;
    __atomic_sub_fetch(&((word *)*(word *)main_heap.pages)[REGION_CELLS_LIVE], 1, __ATOMIC_SEQ_CST);
    return 1;
  }
  if (IS_ARC(*count)) return __atomic_sub_fetch(count, 1, __ATOMIC_ACQ_REL) == ARC_ZERO;
  if (IS_SHARED(*count)) shared_count(value, -1);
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
  Heap *heap = now()->heap;
  // into the running heap: a `Mutex`'s while its lock is held, else `heap`'s; 0: freed already
  if (value) strata_free(value);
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
  // a block an allocator with no heap of its own made (header bit 28) stays on its chain, for the allocator's block to give back
  return strata_free_last(((word *)value)[-1] & ((word)1 << 28) ? 0 : value);
}

// One place fewer holds a value, by its type's release routine (0: a plain type, nothing to do): what compiled code does at a `Drop`.
static void drop_by(word value, word release) {
  if (!release || !is_block(value)) return;
  ((word (*)(word))release)(value);
}

// A block of its own with the words of another, held once.
word strata_copy_block(word value) {
  word *block = (word *)value;
  size_t size = SIZE_OF(block);
  word copy = strata_allocate((word)size);
  memcpy((word *)copy, block, size * 8);
  return copy;
}

// 1 when one place holds a block, so that it can be changed where it is: its count is 1, or it is a block of the
// running arena that no second place took (10.3).
word strata_held_once(word value) {
  if (!is_block(value)) return 0;
  int32_t count = COUNT_OF(value);
  if (count == FREED) freed_block_used(value);
  if (count == 1) return 1;
  if (count != IMMORTAL) return 0;
  uint32_t header = HEADER_OF(value);
  if (header & HELD_TWICE) return 0;
  return (header & PLACED) || (DEPTH_OF(header) != 0 && DEPTH_OF(header) == now()->heap->depth);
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

// Writes `length` bytes at `address` to a descriptor; the count written, or -1.
word strata_write(word descriptor, word address, word length) {
  if (descriptor == 1) return (word)fwrite((char *)address, 1, (size_t)length, stdout);
  fflush(stdout);
  return (word)write((int)descriptor, (char *)address, (size_t)length);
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
#define answer (now()->outside->answer)
#define run_arguments (now()->outside->run_arguments)
#define run_count (now()->outside->run_count)
#define run_room (now()->outside->run_room)
#define run_folder (now()->outside->run_folder)
#define folder_names (now()->outside->folder_names)
#define folder_count (now()->outside->folder_count)

// Takes `bytes`, laid out as `Kept` says, malloc'd, of `size` bytes after the 16 of its head.
static void keep_buffer(Kept *kept, char *bytes, size_t size) {
  free(kept->bytes);
  kept->bytes = bytes;
  kept->size = size;
  ((word *)bytes)[1] = (word)size;
}

static void keep(Kept *kept, const char *bytes, size_t size) {
  char *buffer = malloc(16 + size);
  if (!buffer) out_of_memory();
  memcpy(buffer + 16, bytes, size);
  keep_buffer(kept, buffer, size);
}

// The address of what was kept, for core's `text_of_kept` to copy into a text it allocates.
static word kept_text(Kept *kept) {
  if (!kept->bytes) keep(kept, "", 0);
  return (word)kept->bytes;
}

// `kept_text` of a C string, kept as the task's answer.
static word answer_text(const char *bytes) {
  keep(&answer, bytes, strlen(bytes));
  return (word)answer.bytes;
}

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
  read_->bytes = malloc(16 + room);
  for (;;) {
    size_t more = fread(read_->bytes + 16 + read_->size, 1, room - read_->size, file);
    read_->size += more;
    if (more == 0 || (length >= 0 && read_->size == (size_t)length)) break;
    if (read_->size == room) read_->bytes = realloc(read_->bytes, 16 + (room *= 2));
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
  free(name);
  keep_buffer(&answer, read_.bytes, read_.size);
  return (word)answer.bytes;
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
word strata_argument(word index) { return answer_text(started_argv[index + 1]); }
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

word strata_folder_entry(word index) { return answer_text(folder_names[index]); }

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

// A text's hash, eight bytes at a time: each word of the bytes (the last one
// padded with zeros) mixed in by a multiply and a shift, the length last.
word strata_text_hash(word text) {
  const unsigned char *bytes = (const unsigned char *)text_bytes(text);
  size_t length = (size_t)text_length(text), at = 0;
  uint64_t hash = 1469598103934665603ull;
  for (; at + 8 <= length; at += 8) {
    uint64_t piece;
    memcpy(&piece, bytes + at, 8);
    hash = (hash ^ piece) * 0x9E3779B97F4A7C15ull;
    hash ^= hash >> 29;
  }
  if (at < length) {
    uint64_t piece = 0;
    memcpy(&piece, bytes + at, length - at);
    hash = (hash ^ piece) * 0x9E3779B97F4A7C15ull;
    hash ^= hash >> 29;
  }
  hash = (hash ^ (uint64_t)length) * 0xBF58476D1CE4E5B9ull;
  hash ^= hash >> 31;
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
  return value ? answer_text(value) : 0;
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
  keep(&answer, read_.line, (size_t)read_.length);
  free(read_.line);
  return (word)answer.bytes;
}

#undef last_error
#undef run_output
#undef run_errors
#undef answer
#undef run_arguments
#undef run_count
#undef run_room
#undef run_folder
#undef folder_names
#undef folder_count

#include "tasks.c"
