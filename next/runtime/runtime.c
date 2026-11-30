// The C runtime of Strata-next at L0: one region for the whole run, no counting.
// Compiled code reaches it only through the `extern c` declarations of core.runtime.
// Every value is a 64-bit word. A text is the address of a block: a header word,
// the length in bytes, then the bytes.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef int64_t word;

static int started_argc;
static char **started_argv;

void strata_start(int argc, char **argv) {
  started_argc = argc;
  started_argv = argv;
}

// Counting comes at L2: these hold the place of it.
void strata_dup(word value) { (void)value; }
void strata_drop(word value) { (void)value; }

static char *region;
static size_t region_left;

// `words` zeroed words, never freed.
word strata_allocate(word words) {
  size_t bytes = (size_t)(words < 1 ? 1 : words) * 8;
  if (bytes > region_left) {
    size_t chunk = bytes > (1 << 26) ? bytes : (1 << 26);
    region = calloc(1, chunk);
    if (!region) {
      fputs("panic: out of memory\n", stderr);
      exit(101);
    }
    region_left = chunk;
  }
  char *block = region;
  region += bytes;
  region_left -= bytes;
  return (word)block;
}

static word text_length(word text) { return ((word *)text)[1]; }
static char *text_bytes(word text) { return (char *)text + 16; }

void strata_exit(word code) {
  fflush(stdout);
  exit((int)code);
}

// Stops the program with a message on standard error.
void strata_panic(word message) {
  fflush(stdout);
  fputs("panic: ", stderr);
  fwrite(text_bytes(message), 1, (size_t)text_length(message), stderr);
  fputc('\n', stderr);
  exit(101);
}

// Writes `length` bytes at `address` to a descriptor; the count written, or -1.
word strata_write(word descriptor, word address, word length) {
  if (descriptor == 1) return (word)fwrite((char *)address, 1, (size_t)length, stdout);
  fflush(stdout);
  return (word)write((int)descriptor, (char *)address, (size_t)length);
}

word strata_load_byte(word address, word offset) { return ((unsigned char *)address)[offset]; }
void strata_store_byte(word address, word offset, word value) { ((unsigned char *)address)[offset] = (unsigned char)value; }
void strata_copy_bytes(word to, word from, word count) { memmove((char *)to, (char *)from, (size_t)count); }
void strata_copy_words(word to, word from, word count) { memmove((char *)to, (char *)from, (size_t)count * 8); }
