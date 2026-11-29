#include <ctype.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

static atomic_int flag;

void clear_flag(void) { atomic_store(&flag, 0); }
void set_flag(void) { atomic_store(&flag, 1); }

// Waits up to `ms` milliseconds for `set_flag`: whether it came.
static _Bool wait_flag(int64_t ms) {
  for (int64_t i = 0; i < ms; i++) {
    if (atomic_load(&flag)) return 1;
    usleep(1000);
  }
  return atomic_load(&flag) != 0;
}

_Bool wait_flag_unmarked(int64_t ms) { return wait_flag(ms); }
_Bool wait_flag_marked(int64_t ms) { return wait_flag(ms); }

int64_t mix(int64_t a, double b, int32_t c, const char *s, uint8_t u) { return a + (int64_t)(b * 10) + c * 100 + (int64_t)strlen(s) * 1000 + u * 10000; }
double half(double x) { return x / 2; }
int32_t negate(int32_t x) { return -x; }

static char loud[64];
const char *shout(const char *s) {
  size_t n = strlen(s) < 63 ? strlen(s) : 63;
  for (size_t i = 0; i < n; i++) loud[i] = (char)toupper((unsigned char)s[i]);
  loud[n] = 0;
  return loud;
}

void out_seven(int64_t *x) { *x = 7; }
