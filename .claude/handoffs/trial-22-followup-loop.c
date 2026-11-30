// Trial 22 follow-up: the float loop of trial 22's report in C, per format.
// clang -O2 [-march=armv8.6-a+bf16+fp16] [-DCHECK] -DT=double|float|_Float16|__bf16 loop.c
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#ifndef T
#define T double
#endif
static void bad(void) { fprintf(stderr, "not finite\n"); exit(1); }
#ifdef CHECK
#define C(v) do { if (!(__builtin_fabsf((float)(v)) < __builtin_inff())) bad(); } while (0)
#else
#define C(v)
#endif
int main(int argc, char **argv) {
  long n = argc > 1 ? atol(argv[1]) : 200000000;
  T x = (T)0.3f, h = (T)0.5f, q = (T)0.25f, k = (T)0.9f, e = (T)0.05f;
  for (long i = 0; i < n; i++) {
    T a = x * h; C(a);
    T b = a + q; C(b);
    T c = b * b; C(c);
    T d = c * k; C(d);
    x = d + e; C(x);
  }
  printf("%f\n", (double)x);
  return 0;
}
