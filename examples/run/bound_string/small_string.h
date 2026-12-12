#include <stddef.h>

/* The length of a string. */
size_t strlen(const char *s);

/* Compares at most n bytes of two strings. */
int strncmp(const char *s1, const char *s2, size_t n);

/* The message of an error number. */
char *strerror(int errnum);
