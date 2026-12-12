#include <stddef.h>
#include <stdint.h>

#define SAMPLE_VERSION 3
#define SAMPLE_FLAG 0x10

/* An open sample database. */
typedef struct sample_db sample_db;

typedef enum { SAMPLE_OK, SAMPLE_BUSY = 5, SAMPLE_DONE } sample_status;

/**
 * Opens a database at a path.
 *
 * The handle is NULL when it can't be opened.
 */
sample_db *sample_open(const char *path, int flags);

/* Closes a database. */
int sample_close(sample_db *db);

/* The library's version text. */
const char *sample_version(void);

/* How many rows a table has. */
int64_t sample_rows(sample_db *db, const char *table, sample_status *status);

double sample_mean(const double *values, size_t count);

int sample_printf(const char *format, ...);

int sample_each(sample_db *db, int (*callback)(void *), void *context);

_Bool sample_ready(sample_db *db, uint8_t in);

/* A point on a grid, with a short label. */
typedef struct sample_point { int32_t x; int32_t y; char label[3]; } sample_point;

/* The point at the grid's origin. */
sample_point sample_origin(void);

/* Moves a point by a step. */
int sample_move(sample_point *point, int step);
