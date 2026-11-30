#include <stdint.h>
#include <stdlib.h>

double lab_sum(const double *xs, int64_t n) {
  double s = 0;
  for (int64_t i = 0; i < n; i++) s += xs[i];
  return s;
}

void lab_scale(double *xs, int64_t n, double k) {
  for (int64_t i = 0; i < n; i++) xs[i] *= k;
}

int64_t lab_alignment(const double *xs) { return (int64_t)((uintptr_t)xs % 64); }

int64_t lab_byte_sum(const uint8_t *xs, int64_t n) {
  int64_t s = 0;
  for (int64_t i = 0; i < n; i++) s += xs[i];
  return s;
}

static int64_t live;

void *buffer_new(int64_t n) {
  live++;
  return calloc((size_t)n, 8);
}

void buffer_free(void *b) {
  live--;
  free(b);
}

int64_t buffers_live(void) { return live; }
