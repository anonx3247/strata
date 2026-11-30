#include <stdint.h>
#include <string.h>
int64_t lab_byte_sum(const uint8_t *xs, int64_t n) { int64_t s = 0; for (int64_t i = 0; i < n; i++) s += xs[i]; return s; }
void lab_fill(uint8_t *xs, int64_t n, uint8_t b) { memset(xs, b, (size_t)n); }
int64_t lab_address(const void *xs) { return (int64_t)(uintptr_t)xs; }
