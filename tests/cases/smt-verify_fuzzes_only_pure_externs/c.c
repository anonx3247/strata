#include <stdint.h>

// No effect outside the result. Wrong at INT64_MIN, where -x overflows.
int64_t magnitude(int64_t x) { return x < 0 ? -x : x; }

// Not marked pure: verify never runs it. Wrong at 7.
int64_t counted(int64_t x) { return x == 7 ? -1 : (x < 0 ? 0 : x); }
