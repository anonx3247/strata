#include <stdint.h>

/** A counter C owns. */
typedef struct lab_counter lab_counter;

/** A new counter at zero. */
lab_counter *lab_counter_new(void);

/** Adds `n`: the new total. */
int64_t lab_counter_add(lab_counter *c, int64_t n);

/** Frees a counter. */
void lab_counter_free(lab_counter *c);

/** Counters made and not freed. */
int64_t lab_live(void);

/** A greeting C keeps. */
const char *lab_name(void);

/** Calls `f`: a callback, which doesn't cross. */
int lab_call(int (*f)(int));

#define LAB_LIMIT 100
#define LAB_TWICE (LAB_LIMIT | (1<<8))
#define LAB_TITLE "lab"
