#include <stdlib.h>
#include "lab.h"
struct lab_counter { int64_t total; };
static int64_t live;
lab_counter *lab_counter_new(void) { live++; return calloc(1, sizeof(lab_counter)); }
int64_t lab_counter_add(lab_counter *c, int64_t n) { return c->total += n; }
void lab_counter_free(lab_counter *c) { live--; free(c); }
int64_t lab_live(void) { return live; }
const char *lab_name(void) { return "a lab"; }
int lab_call(int (*f)(int)) { return f(1); }
