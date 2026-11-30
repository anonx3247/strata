#include <stdint.h>
#include <unistd.h>

// Waits without being marked `blocking`: it holds its carrier.
void hold_carrier(int64_t ms) { usleep((useconds_t)(ms * 1000)); }
