// The C runtime of Strata-next at L0: one region for the whole run, no counting.
// Compiled code reaches it only through the declarations of core.runtime.
// Every value is a 64-bit word, and every function here takes and gives words.
// A text is the address of a block: a header word, the length in bytes, then
// the bytes. A truth value is 0 or 1.

#include <dirent.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef int64_t word;
typedef __int128 wide;

static int started_argc;
static char **started_argv;

// A fault of the machine is a panic too: a stack too deep (an address near
// the stack's own), or an address that is no value's.
static char *stack_top;

static void on_fault(int signal_number, siginfo_t *info, void *context) {
  (void)signal_number;
  (void)context;
  fflush(stdout);
  char *address = (char *)info->si_addr;
  long distance = (long)(stack_top - address);
  static const char deep[] = "panic: the stack is too deep\n";
  static const char wild[] = "panic: a memory fault: an address is not a value's\n";
  if (distance >= 0 && distance < ((long)1 << 31)) {
    if (write(2, deep, sizeof deep - 1) < 0) {}
  } else {
    if (write(2, wild, sizeof wild - 1) < 0) {}
  }
  _exit(3);
}

static char fault_stack[1 << 16];

void strata_start(int argc, char **argv) {
  started_argc = argc;
  started_argv = argv;
  stack_t alternate = {.ss_sp = fault_stack, .ss_size = sizeof fault_stack, .ss_flags = 0};
  sigaltstack(&alternate, NULL);
  stack_top = (char *)&argc;
  struct sigaction action = {0};
  action.sa_sigaction = on_fault;
  action.sa_flags = SA_ONSTACK | SA_SIGINFO;
  sigaction(SIGSEGV, &action, NULL);
  sigaction(SIGBUS, &action, NULL);
}

// Counting comes at L2: these hold the place of it.
void strata_dup(word value) { (void)value; }
void strata_drop(word value) { (void)value; }

static void fail(const char *message) {
  fflush(stdout);
  fprintf(stderr, "panic: %s\n", message);
  exit(3);
}

static char *region;
static size_t region_left;

// `words` zeroed words, never freed.
word strata_allocate(word words) {
  size_t bytes = (size_t)(words < 1 ? 1 : words) * 8;
  if (bytes > region_left) {
    size_t chunk = bytes > ((size_t)1 << 26) ? bytes : ((size_t)1 << 26);
    region = calloc(1, chunk);
    if (!region) fail("out of memory");
    region_left = chunk;
  }
  char *block = region;
  region += bytes;
  region_left -= bytes;
  return (word)block;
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
  fflush(stdout);
  exit((int)code);
}

// Stops the program with a message on standard error.
word strata_panic(word message) {
  fflush(stdout);
  fputs("panic: ", stderr);
  fwrite(text_bytes(message), 1, (size_t)text_length(message), stderr);
  fputc('\n', stderr);
  exit(3);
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

word strata_integer_mul(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed), product;
  if (__builtin_mul_overflow(a, b, &product)) fail("an integer operation overflows its type");
  return within(product, bits, is_signed);
}

// Euclidean: the remainder is never negative.
word strata_integer_div(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed);
  if (b == 0) fail("a division by zero");
  wide quotient = a / b, remainder = a % b;
  if (remainder < 0) quotient += b > 0 ? -1 : 1;
  return within(quotient, bits, is_signed);
}

word strata_integer_rem(word left, word right, word bits, word is_signed) {
  wide a = exact(left, is_signed), b = exact(right, is_signed);
  if (b == 0) fail("a division by zero");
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
      if (__builtin_mul_overflow(result, factor, &result)) fail("an integer operation overflows its type");
      within(result, bits, is_signed);
    }
    left >>= 1;
    if (left > 0 && __builtin_mul_overflow(factor, factor, &factor)) fail("an integer operation overflows its type");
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
static word last_error;

word strata_last_error(void) { return last_error ? last_error : text_of("", 0); }

word strata_print_line(word text) {
  fwrite(text_bytes(text), 1, (size_t)text_length(text), stdout);
  fputc('\n', stdout);
  return 0;
}

static word note_error(const char *what, const char *path) {
  char message[1024];
  int length = snprintf(message, sizeof message, "%s: %s", path, what);
  last_error = text_of(message, (size_t)(length < (int)sizeof message ? length : (int)sizeof message - 1));
  return 0;
}

// The text of a file, or 0 with the reason in `strata_last_error`.
word strata_read_file(word path) {
  char *name = c_string(path);
  FILE *file = fopen(name, "rb");
  if (!file) return note_error("cannot be read", name);
  fseek(file, 0, SEEK_END);
  long length = ftell(file);
  fseek(file, 0, SEEK_SET);
  word text = new_text(length);
  size_t got = fread(text_bytes(text), 1, (size_t)length, file);
  fclose(file);
  if (got != (size_t)length) return note_error("cannot be read", name);
  return text;
}

// 1, or 0 with the reason in `strata_last_error`.
word strata_write_file(word path, word text) {
  char *name = c_string(path);
  FILE *file = fopen(name, "wb");
  if (!file) return note_error("cannot be written", name);
  size_t put = fwrite(text_bytes(text), 1, (size_t)text_length(text), file);
  fclose(file);
  if (put != (size_t)text_length(text)) return note_error("cannot be written", name);
  return 1;
}

word strata_argument_count(void) { return started_argc > 0 ? started_argc - 1 : 0; }
word strata_argument(word index) { return text_of(started_argv[index + 1], strlen(started_argv[index + 1])); }

word strata_is_folder(word path) {
  struct stat found;
  return stat(c_string(path), &found) == 0 && S_ISDIR(found.st_mode);
}

static char **folder_names;
static word folder_count;

static int by_name(const void *left, const void *right) { return strcmp(*(char *const *)left, *(char *const *)right); }

// Reads a folder's entry names, sorted: how many, or -1 with the reason in `strata_last_error`.
word strata_list_folder(word path) {
  char *name = c_string(path);
  DIR *folder = opendir(name);
  if (!folder) {
    note_error("cannot be listed", name);
    return -1;
  }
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

word strata_text_hash(word text) {
  uint64_t hash = 1469598103934665603ull;
  for (word at = 0; at < text_length(text); at++) hash = (hash ^ (unsigned char)text_bytes(text)[at]) * 1099511628211ull;
  return (word)(hash & 0x7FFFFFFFFFFFFFFFull);
}

// Running a program: its name and arguments are given one by one, then it is
// run with a text as its standard input, and its output is read back.
#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;
static char **run_arguments;
static size_t run_count, run_room;
static word run_output, run_errors;
static char *run_folder;

// The folder the next program runs in; an empty text is the current one.
word strata_run_folder(word folder) {
  run_folder = text_length(folder) > 0 ? c_string(folder) : NULL;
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

static word file_text(int descriptor) {
  off_t length = lseek(descriptor, 0, SEEK_END);
  lseek(descriptor, 0, SEEK_SET);
  word text = new_text((word)length);
  off_t got = 0;
  while (got < length) {
    ssize_t part = read(descriptor, text_bytes(text) + got, (size_t)(length - got));
    if (part <= 0) break;
    got += part;
  }
  close(descriptor);
  return text;
}

static int scratch_file(void) {
  char name[] = "/tmp/strata-run-XXXXXX";
  int descriptor = mkstemp(name);
  if (descriptor >= 0) unlink(name);
  return descriptor;
}

// Runs the program whose name and arguments were given: its exit code, or -1
// with the reason in `strata_last_error` when it can't be started.
word strata_run(word input) {
  fflush(stdout);
  int in = scratch_file(), out = scratch_file(), err = scratch_file();
  if (in < 0 || out < 0 || err < 0 || run_count == 0) {
    run_count = 0;
    note_error("cannot be run", "a program");
    return -1;
  }
  if (write(in, text_bytes(input), (size_t)text_length(input)) < 0) {}
  lseek(in, 0, SEEK_SET);
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, in, 0);
  posix_spawn_file_actions_adddup2(&actions, out, 1);
  posix_spawn_file_actions_adddup2(&actions, err, 2);
  if (run_folder) posix_spawn_file_actions_addchdir(&actions, run_folder);
  pid_t child;
  int failed = posix_spawnp(&child, run_arguments[0], &actions, NULL, run_arguments, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(in);
  int status = 0;
  if (failed) {
    note_error("cannot be run", run_arguments[0]);
    run_count = 0;
    close(out);
    close(err);
    return -1;
  }
  waitpid(child, &status, 0);
  run_count = 0;
  run_folder = NULL;
  run_output = file_text(out);
  run_errors = file_text(err);
  return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

word strata_run_output(void) { return run_output ? run_output : text_of("", 0); }
word strata_run_errors(void) { return run_errors ? run_errors : text_of("", 0); }

word strata_print_error_line(word text) {
  fflush(stdout);
  fwrite(text_bytes(text), 1, (size_t)text_length(text), stderr);
  fputc('\n', stderr);
  return 0;
}

// The value of an environment variable, or 0 when it is not set.
word strata_environment(word name) {
  char *value = getenv(c_string(name));
  return value ? text_of(value, strlen(value)) : 0;
}

word strata_file_exists(word path) {
  struct stat found;
  return stat(c_string(path), &found) == 0;
}

word strata_remove_file(word path) {
  char *name = c_string(path);
  if (remove(name) != 0) return note_error("cannot be removed", name);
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
  if (mkdir(name, 0777) != 0 && !(stat(name, &found) == 0 && S_ISDIR(found.st_mode))) return note_error("cannot be made", name);
  return 1;
}
