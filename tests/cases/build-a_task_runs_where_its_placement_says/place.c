#include <pthread.h>
#include <stdint.h>
#include <unistd.h>

// A C library that keeps state per thread and waits.
static _Thread_local int64_t calls_here;

int64_t thread_number(void) { return (int64_t)(uintptr_t)pthread_self(); }
int64_t count_call(void) { return ++calls_here; }
void wait_ms(int64_t ms) { usleep((useconds_t)(ms * 1000)); }
