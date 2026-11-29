#include <stdint.h>

void *strata_run_begin(void);
int64_t strata_run_end(void *hold, int64_t failed);
int32_t strata_test(void (*f)(void));

static void nothing(void) {}

// A run on this thread, as a host's compile-time code runs.
int64_t run_nothing(void) { return strata_run_end(strata_run_begin(), 0); }

// A test run inside the running one.
int64_t test_nothing(void) { return strata_test(nothing); }
