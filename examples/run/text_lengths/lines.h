#include <stddef.h>

/* A stream of a command's output. */
typedef struct stream stream;

/* Runs a shell command, its output read through a stream. */
stream *popen(const char *command, const char *mode);

/* Waits for a command to end, giving its status. */
int pclose(stream *stream);

/* The next line of a stream: its bytes, with no NUL after them, and their count written through `length`. */
char *fgetln(stream *stream, size_t *length);
