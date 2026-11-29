#include <locale.h>
#include <stdint.h>

// A C library that sets the locale, as some do: numbers then use the
// locale's point (a comma in German).
int32_t use_german_numbers(void) { return setlocale(LC_NUMERIC, "de_DE.UTF-8") != 0; }
